// Downloads on an iPhone once the app is left: Dart stops, the system gets the
// list of what is missing, and Dart goes on from what it finds on return. The
// repository is the real one, against a real socket; only the native side is
// played, by [_Phone].
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/download/data/datasources/download_background_session.dart';
import 'package:soplay/features/download/data/datasources/download_keep_alive.dart';
import 'package:soplay/features/download/data/datasources/download_local_data_source.dart';
import 'package:soplay/features/download/data/datasources/download_native_data_source.dart';
import 'package:soplay/features/download/data/datasources/download_transfer_data_source.dart';
import 'package:soplay/features/download/data/repositories/download_repository_impl.dart';
import 'package:soplay/features/download/data/storage/download_storage.dart';
import 'package:soplay/features/download/domain/entities/download_failure.dart';
import 'package:soplay/features/download/domain/entities/download_request.dart';
import 'package:soplay/features/download/domain/entities/download_status.dart';
import 'package:soplay/features/download/domain/repositories/download_repository.dart';

const _site = 'http://cdn.test';
const _pieceBytes = 16 * 1024 * 1024;

typedef _File = Map<Object?, Object?>;

TestDefaultBinaryMessenger get _messenger =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

/// The native side: it keeps what it is handed, and the test says how much of
/// that was fetched before the app came back.
class _Phone {
  _Phone(this._client);

  final HttpClient _client;
  final calls = <String>[];
  final starts = <String, Map<Object?, Object?>>{};
  final handed = <String, List<_File>>{};
  final _got = <Object?>{};

  /// Downloads the system gave up on.
  final lost = <String>{};
  bool held = false;
  bool away = false;
  int? free;

  /// What happens before `start` is answered.
  Future<void> Function(String id)? onStart;

  /// Holds the answer to `take` until something is cancelled.
  Completer<void>? takeWaits;

  List<_File> files(String id) => handed[id] ?? const [];

  Future<Object?> answer(MethodCall call) async {
    calls.add(call.method);
    final args = (call.arguments as Map?) ?? const {};
    switch (call.method) {
      case 'isAway':
        return away;
      case 'freeBytes':
        return free;
      case 'start':
        final id = args['id'] as String;
        starts[id] = args.cast<Object?, Object?>();
        handed[id] = (args['files'] as List).cast<_File>();
        await onStart?.call(id);
        return true;
      case 'take':
        final all = args['finishedOnly'] != true;
        final taken = [
          for (final id in handed.keys)
            if (all || _isDone(id) || lost.contains(id)) id,
        ];
        final done = taken.where(_isDone).toList();
        taken.forEach(handed.remove);
        await takeWaits?.future;
        return {
          'done': done,
          'left': [
            for (final id in taken)
              if (!done.contains(id)) id,
          ],
          'kept': {for (final e in handed.entries) e.key: e.value.length},
        };
      case 'cancel':
        handed.remove(args['id']);
        takeWaits?.complete();
      case 'cancelAll':
        handed.clear();
    }
    return null;
  }

  bool _isDone(String id) => files(id).every((f) => _got.contains(f['path']));

  /// What the Swift side does with one file: keeps the answer only when it is
  /// the one asked for.
  Future<bool> fetch(_File file) async {
    final request = await _client.getUrl(Uri.parse(file['url'] as String));
    (file['headers'] as Map).forEach((k, v) => request.headers.set('$k', '$v'));
    final from = file['from'] as int?;
    final length = file['length'] as int?;
    if (from != null) {
      request.headers.set('range', 'bytes=$from-${from + length! - 1}');
    }
    final response = await request.close();
    final body = BytesBuilder(copy: false);
    await response.forEach(body.add);
    final ok = length == null
        ? response.statusCode == 200
        : response.statusCode == 206 && body.length == length;
    if (!ok) return false;
    File(file['path'] as String).writeAsBytesSync(body.takeBytes());
    _got.add(file['path']);
    return true;
  }

  Future<void> tell(MethodChannel channel, String method) {
    final answered = Completer<void>();
    unawaited(
      _messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method)),
        (_) => answered.complete(),
      ),
    );
    return answered.future;
  }
}

Future<void> _become(String state) => _messenger.handlePlatformMessage(
  SystemChannels.lifecycle.name,
  const StringCodec().encodeMessage('AppLifecycleState.$state'),
  (_) {},
);

Future<void> _until(bool Function() met, String what) async {
  final waited = Stopwatch()..start();
  while (!met()) {
    if (waited.elapsed.inSeconds > 10) fail('never happened: $what');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late Directory dir;
  late HttpServer server;
  late HttpClient client;
  late HiveService hive;
  late DownloadRepositoryImpl repo;
  late _Phone phone;
  final open = <DownloadRepositoryImpl>[];

  final hits = <String>[];
  late Future<void> Function(HttpRequest) handle;

  /// Holds a response half way until the test lets it go on.
  late Completer<void> gate;
  var network = 'wifi';

  HttpClient toServer() =>
      HttpClient()
        ..connectionFactory = (uri, _, _) =>
            Socket.startConnect(InternetAddress.loopbackIPv4, server.port);

  DownloadRepositoryImpl launch() {
    final r = DownloadRepositoryImpl(
      local: DownloadLocalDataSource(),
      storage: DownloadStorage(),
      native: const DownloadNativeDataSource(),
      transfer: DownloadTransferDataSource(
        dio: Dio()
          ..httpClientAdapter = IOHttpClientAdapter(createHttpClient: toServer),
      ),
      hive: hive,
    );
    open.add(r);
    return r;
  }

  /// The process is gone: nothing of [r] runs or listens any more.
  Future<void> kill(DownloadRepositoryImpl r) async {
    r.dispose();
    open.remove(r);
  }

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    dir = await Directory.systemTemp.createTemp('sozo-hand-over-');
    Hive.init('${dir.path}/hive');
    await Hive.openBox<dynamic>(AppConstants.authBox);
    await Hive.openBox<dynamic>(AppConstants.settingsBox);
    await Hive.openBox<dynamic>(AppConstants.downloadBox);
    hive = HiveService();
    await hive.setDownloadLocation(dir.path);

    hits.clear();
    gate = Completer<void>();
    network = 'wifi';
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      hits.add(
        '${request.uri.path} ${request.headers.value('range') ?? ''}'.trim(),
      );
      try {
        await handle(request);
        await request.response.close();
      } catch (_) {
        // The other end hung up.
      }
    });
    client = toServer();
    phone = _Phone(client);

    _messenger.setMockMethodCallHandler(
      DownloadBackgroundSession.channel,
      phone.answer,
    );
    _messenger.setMockMethodCallHandler(
      DownloadKeepAlive.channel,
      (call) async => call.method == 'isHeld' ? phone.held : null,
    );
    _messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity'),
      (_) async => [network],
    );
    _messenger.setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    await _become('resumed');
    repo = launch();
  });

  /// A row says `completed` or `failed` a moment before its transfer has let
  /// go of the queue.
  Future<void> slotsFree([DownloadRepositoryImpl? of]) =>
      _until(() => (of ?? repo).isIdle, 'the queue at rest');

  tearDown(() async {
    if (!gate.isCompleted) gate.complete();
    for (final r in open.toList()) {
      await r.clearAll();
      await slotsFree(r);
      await kill(r);
    }
    client.close(force: true);
    await server.close(force: true);
    await Hive.close();
    await dir.delete(recursive: true);
    debugDefaultTargetPlatformOverride = null;
  });

  String folder(String id) => '${dir.path}/downloads/$id';
  DownloadStatus? status(String id) => repo.byId(id)?.status;
  Future<void> completed(String id) => _until(
    () => status(id) == DownloadStatus.completed,
    'completed, but ${status(id)} ${repo.byId(id)?.failureDetail}',
  );

  Future<void> leave() => _become('inactive');
  Future<void> goHome() => _become('paused');
  Future<void> comeBack() => _become('resumed');

  Future<String> download(String path, {int? episode}) async {
    final request = DownloadRequest.video(
      contentUrl: 'https://site.test/show',
      provider: 'p',
      title: 'Show',
      sourceUrl: '$_site$path',
      headers: const {'Referer': 'https://site.test/'},
      episodeNumber: episode,
    );
    await repo.enqueue(request);
    return request.id;
  }

  test('a nearly full iPhone is told so before the download starts', () async {
    handle = (r) async => r.response.add([1, 2, 3]);
    Future<EnqueueOutcome> ask() => repo.enqueue(
      DownloadRequest.video(
        contentUrl: 'https://site.test/film',
        provider: 'p',
        title: 'Film',
        sourceUrl: '$_site/film.mp4',
      ),
    );
    phone.free = 200 * 1024 * 1024;
    expect(await ask(), EnqueueOutcome.noSpace);
    expect(repo.items(), isEmpty);
    expect(hits, isEmpty);

    phone.free = 900 * 1024 * 1024;
    expect(await ask(), EnqueueOutcome.started);
  });

  group('one file', () {
    final film = Uint8List.fromList(
      List.generate(2 * _pieceBytes + 500000, (i) => (i * 31 + (i >> 9)) & 255),
    );
    const first = 300000;

    /// Sends [first] bytes of an answer and the rest once the gate opens.
    Future<void> serve(HttpRequest r, {bool ranges = true}) async {
      final asked = RegExp(
        r'bytes=(\d+)-(\d*)',
      ).firstMatch(r.headers.value('range') ?? '');
      var from = 0;
      var to = film.length;
      if (ranges) {
        r.response.headers.set('accept-ranges', 'bytes');
        if (asked != null) {
          from = int.parse(asked.group(1)!);
          to = (int.tryParse(asked.group(2)!) ?? film.length - 1) + 1;
          r.response.statusCode = 206;
          r.response.headers.set(
            'content-range',
            'bytes $from-${to - 1}/${film.length}',
          );
        }
      }
      r.response
        ..bufferOutput = false
        ..contentLength = to - from;
      final whole = to - from <= first || (asked != null && ranges);
      final head = whole ? to : from + first;
      r.response.add(Uint8List.sublistView(film, from, head));
      await r.response.flush();
      if (whole) return;
      await gate.future;
      r.response.add(Uint8List.sublistView(film, head, to));
    }

    Future<String> halfWay() async {
      final id = await download('/film.mp4');
      final part = File('${folder(id)}/video.mp4.part');
      await _until(
        () => part.existsSync() && part.lengthSync() == first,
        'the first bytes on disk',
      );
      return id;
    }

    /// Until the first piece is on its way into the file.
    Future<void> joining(String id) async {
      final part = File('${folder(id)}/video.mp4.part');
      while (part.lengthSync() <= first) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    void whole(String id) {
      final file = File('${folder(id)}/video.mp4');
      expect(listEquals(file.readAsBytesSync(), film), isTrue);
      final others = [
        for (final e in Directory(folder(id)).listSync())
          if (e.path != file.path && !e.path.contains('/item.json')) e.path,
      ];
      expect(others, isEmpty);
    }

    test(
      'goes over in pieces, and Dart continues where the finished ones end',
      () async {
        handle = serve;
        final id = await halfWay();
        await leave();
        await _until(() => phone.files(id).isNotEmpty, 'the hand-over');

        final files = phone.files(id);
        expect(files.map((f) => (f['from'], f['length'])), [
          (first, _pieceBytes),
          (first + _pieceBytes, _pieceBytes),
          (first + 2 * _pieceBytes, 500000 - first),
        ]);
        expect(files.first['url'], '$_site/film.mp4');
        expect(
          files.first['headers'],
          allOf(
            containsPair('Referer', 'https://site.test/'),
            contains('User-Agent'),
          ),
        );
        expect(phone.starts[id], containsPair('wifiOnly', false));
        expect(phone.starts[id], containsPair('oneByOne', true));
        expect(
          phone.starts[id],
          containsPair('expectedBytes', film.length - first),
        );
        // Dart has let go of the file.
        expect(File('${folder(id)}/video.mp4.part').lengthSync(), first);
        expect(hits, ['/film.mp4']);

        await goHome();
        expect(await phone.fetch(files.first), isTrue);
        hits.clear();
        await comeBack();
        await completed(id);
        expect(hits, ['/film.mp4 bytes=${first + _pieceBytes}-']);
        whole(id);
      },
    );

    test('the app was closed meanwhile, and the link has expired since: with '
        'every byte here it is not needed', () async {
      handle = serve;
      final id = await halfWay();
      await leave();
      await _until(() => phone.files(id).isNotEmpty, 'the hand-over');
      await goHome();
      for (final file in phone.files(id).toList()) {
        expect(await phone.fetch(file), isTrue);
      }
      await kill(repo);

      handle = (r) async => r.response.statusCode = 403;
      hits.clear();
      await comeBack();
      repo = launch();
      expect(status(id), DownloadStatus.downloading);
      await repo.resumeInterrupted();
      await completed(id);
      expect(hits, isEmpty);
      whole(id);
    });

    test('started by the system, it leaves the unfinished one alone', () async {
      handle = serve;
      final id = await halfWay();
      await leave();
      await _until(() => phone.files(id).isNotEmpty, 'the hand-over');
      await goHome();
      await kill(repo);

      phone.away = true;
      hits.clear();
      repo = launch();
      await repo.resumeInterrupted();
      expect(phone.files(id), isNotEmpty);
      expect(hits, isEmpty);

      gate.complete();
      await comeBack();
      await completed(id);
      whole(id);
    });

    test('a link that expired says so, and keeps what was fetched', () async {
      handle = serve;
      final id = await halfWay();
      await leave();
      await _until(() => phone.files(id).isNotEmpty, 'the hand-over');
      await goHome();
      expect(await phone.fetch(phone.files(id).first), isTrue);
      handle = (r) async => r.response.statusCode = 403;
      expect(await phone.fetch(phone.files(id)[1]), isFalse);

      await comeBack();
      await _until(() => status(id) == DownloadStatus.failed, 'the failure');
      expect(repo.byId(id)!.failure, DownloadFailureKind.refused);
      expect(File('${folder(id)}/video.mp4').existsSync(), isFalse);
      expect(
        File('${folder(id)}/video.mp4.part').lengthSync(),
        first + _pieceBytes,
      );

      // The link is resolved again: only the rest is asked for.
      await slotsFree();
      handle = serve;
      hits.clear();
      await repo.retry(id);
      await completed(id);
      expect(hits, ['/film.mp4 bytes=${first + _pieceBytes}-']);
      whole(id);
    });

    test('a server without ranges keeps its connection until the last moment, '
        'then the file is asked for whole', () async {
      handle = (r) => serve(r, ranges: false);
      final id = await halfWay();
      await leave();
      await goHome();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(phone.files(id), isEmpty);

      await phone.tell(DownloadKeepAlive.channel, 'expiring');
      final file = phone.files(id).single;
      expect(file['from'], isNull);
      expect(phone.starts[id], containsPair('expectedBytes', film.length));
      gate.complete();
      expect(await phone.fetch(file), isTrue);
      hits.clear();
      await comeBack();
      await completed(id);
      expect(hits, isEmpty);
      whole(id);
    });

    test('a queued one from such a server goes over as it starts', () async {
      handle = (r) => serve(r, ranges: false);
      for (var e = 1; e <= 3; e++) {
        await download('/$e.mp4', episode: e);
      }
      await _until(() => hits.length == 2, 'two running');
      await leave();
      await goHome();
      await phone.tell(DownloadKeepAlive.channel, 'expiring');
      await _until(() => phone.handed.length == 3, 'the queued one');
    });

    test(
      'a glance at Control Centre costs nothing but the reconnect',
      () async {
        handle = serve;
        final id = await halfWay();
        unawaited(leave());
        await comeBack();
        gate.complete();
        await completed(id);
        expect(phone.handed, isEmpty);
        whole(id);
      },
    );

    test('removed while the system has it, it stays removed', () async {
      handle = serve;
      final id = await halfWay();
      await leave();
      await _until(() => phone.files(id).isNotEmpty, 'the hand-over');
      await goHome();
      await repo.remove(id);
      expect(phone.handed, isEmpty);
      expect(Directory(folder(id)).existsSync(), isFalse);

      hits.clear();
      await comeBack();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(repo.byId(id), isNull);
      expect(hits, isEmpty);
    });

    test('paused while the system has it, it waits to be resumed', () async {
      handle = serve;
      final id = await halfWay();
      await leave();
      await _until(() => phone.files(id).isNotEmpty, 'the hand-over');
      expect(await phone.fetch(phone.files(id).first), isTrue);
      await repo.pause(id);
      expect(phone.handed, isEmpty);
      await comeBack();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(status(id), DownloadStatus.paused);

      hits.clear();
      await repo.resume(id);
      await completed(id);
      expect(hits, ['/film.mp4 bytes=${first + _pieceBytes}-']);
      whole(id);
    });

    test('removed or paused just as it is taken back, it does not start '
        'again', () async {
      handle = serve;
      for (final (remove, fetched) in [
        (true, false),
        (true, true),
        (false, false),
        (false, true),
      ]) {
        final id = await halfWay();
        await leave();
        await _until(() => phone.files(id).isNotEmpty, 'the hand-over');
        await goHome();
        if (fetched) {
          for (final file in phone.files(id).toList()) {
            await phone.fetch(file);
          }
        }
        hits.clear();
        phone.takeWaits = Completer<void>();
        await comeBack();
        await _until(() => phone.calls.last == 'take', 'the return');
        await (remove ? repo.remove(id) : repo.pause(id));
        await Future<void>.delayed(const Duration(milliseconds: 300));
        phone.takeWaits = null;
        expect(status(id), remove ? isNull : DownloadStatus.paused);
        expect(hits, isEmpty);
        await repo.remove(id);
      }
    });

    test('paused while its pieces are being joined, it stays paused', () async {
      handle = serve;
      final id = await halfWay();
      await leave();
      await _until(() => phone.files(id).isNotEmpty, 'the hand-over');
      await goHome();
      for (final file in phone.files(id).toList()) {
        expect(await phone.fetch(file), isTrue);
      }
      await comeBack();
      await joining(id);
      await repo.pause(id);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(status(id), DownloadStatus.paused);

      hits.clear();
      await repo.resume(id);
      await completed(id);
      expect(hits, isEmpty);
      whole(id);
    });

    test('waiting for Wi-Fi does not stop pieces being joined', () async {
      handle = serve;
      final id = await halfWay();
      await leave();
      await _until(() => phone.files(id).isNotEmpty, 'the hand-over');
      await goHome();
      for (final file in phone.files(id).toList()) {
        expect(await phone.fetch(file), isTrue);
      }
      network = 'mobile';
      hits.clear();
      await comeBack();
      await joining(id);
      await hive.setDownloadWifiOnly(true);
      await completed(id);
      expect(hits, isEmpty);
      whole(id);
    });

    test('where iOS keeps the app running, Dart goes on until told', () async {
      handle = serve;
      phone.held = true;
      final id = await halfWay();
      await leave();
      await goHome();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(phone.handed, isEmpty);

      await phone.tell(DownloadKeepAlive.channel, 'expiring');
      expect(phone.files(id), hasLength(3));
    });

    test('no other platform touches the channels', () async {
      handle = serve;
      for (final platform in [
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.android,
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        final session = DownloadBackgroundSession()
          ..listen(
            onLeaving: () => fail('left on $platform'),
            onGone: () => fail('gone on $platform'),
            onReturned: () => fail('returned on $platform'),
            onFinished: () async => fail('finished on $platform'),
          );
        expect(await session.isAway(), isFalse);
        expect((await session.take()).done, isEmpty);
        await session.cancelAll();
        session.dispose();
      }
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final id = await halfWay();
      await leave();
      await goHome();
      gate.complete();
      await completed(id);
      await comeBack();
      await repo.resumeInterrupted();
      await repo.remove(id);
      expect(phone.calls, isEmpty);
    });
  });

  group('segments', () {
    const count = 12;
    var allowed = 4;
    var alive = true;

    List<int> segment(String name) => [0x47, 0x40, ...utf8.encode(name * 20)];

    Future<void> serve(HttpRequest r) async {
      final path = r.uri.path;
      if (!alive) {
        r.response.statusCode = 403;
      } else if (path.endsWith('master.m3u8')) {
        r.response.write('''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="en",DEFAULT=YES,URI="sound.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=1280x720,AUDIO="a"
video.m3u8
''');
      } else if (path.endsWith('.m3u8')) {
        final stem = path.split('/').last.split('.').first;
        final n = stem == 'sound' ? 2 : count;
        r.response.write('#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k.key"\n');
        for (var i = 0; i < n; i++) {
          r.response.write('#EXTINF:4,\n$stem-$i.ts\n');
        }
      } else if (path.endsWith('.key')) {
        r.response.add(List.filled(16, 0));
      } else {
        final index = int.parse(RegExp(r'-(\d+)\.ts').firstMatch(path)![1]!);
        if (index >= allowed) await gate.future;
        r.response.add(segment(path));
      }
    }

    setUp(() {
      allowed = 4;
      alive = true;
      handle = serve;
    });

    int here(String id) => [
      for (var i = 0; i < count; i++)
        if (File('${folder(id)}/seg_$i.ts').existsSync()) i,
    ].length;

    Future<String> started(String path, {int? episode}) async {
      final id = await download(path, episode: episode);
      await _until(() => here(id) == allowed, 'the first segments');
      return id;
    }

    void whole(String id, String path) {
      for (var i = 0; i < count; i++) {
        expect(
          File('${folder(id)}/seg_$i.ts').readAsBytesSync(),
          segment('$path-$i.ts'),
        );
      }
      expect(
        Directory(folder(id)).listSync().where((e) => e.path.contains('away')),
        isEmpty,
      );
    }

    test('only the missing ones go over, and only what the system did not '
        'get is fetched again', () async {
      final id = await started('/v/index.m3u8');
      await leave();
      await _until(() => phone.files(id).isNotEmpty, 'the hand-over');
      final files = phone.files(id).toList();
      expect(
        [for (final f in files) (f['path'] as String).split('/').last],
        [for (var i = 4; i < count; i++) 'seg_$i.ts.away.part'],
      );
      expect(phone.starts[id], containsPair('oneByOne', false));

      await goHome();
      gate.complete();
      for (final i in [0, 1, 2, 5]) {
        expect(await phone.fetch(files[i]), isTrue);
      }
      // One of them is an error page under a good status.
      File(files[2]['path'] as String).writeAsStringSync('<html>no</html>');

      hits.clear();
      await comeBack();
      await completed(id);
      expect(
        hits,
        unorderedEquals([
          '/v/index.m3u8',
          for (final i in [6, 7, 8, 10, 11]) '/v/index-$i.ts',
        ]),
      );
      whole(id, '/v/index');
      expect(repo.byId(id)!.totalUnits, count);
    });

    test('in another quality nothing of the first is used, nor what the system '
        'had got of it', () async {
      final id = await started('/v/index.m3u8');
      await leave();
      await _until(() => phone.files(id).isNotEmpty, 'the hand-over');
      await goHome();
      gate.complete();
      for (final file in phone.files(id).take(3).toList()) {
        expect(await phone.fetch(file), isTrue);
      }
      await repo.pause(id);
      expect(phone.handed, isEmpty);
      await comeBack();

      await download('/w/index.m3u8');
      await completed(id);
      whole(id, '/w/index');
    });

    test('an episode with its own sound and key is finished without the source '
        'after the app was closed', () async {
      final id = await started('/v/master.m3u8');
      await leave();
      await _until(() => phone.files(id).isNotEmpty, 'the hand-over');
      await goHome();
      gate.complete();
      for (final file in phone.files(id).toList()) {
        expect(await phone.fetch(file), isTrue);
      }
      await kill(repo);

      alive = false;
      hits.clear();
      await comeBack();
      repo = launch();
      await repo.resumeInterrupted();
      await completed(id);
      expect(hits, isEmpty);
      whole(id, '/v/video');
      String text(String name) =>
          File('${folder(id)}/$name').readAsStringSync();
      expect(text('index.m3u8'), contains('URI="audio.m3u8"'));
      expect(text('audio.m3u8'), contains('aud_1.ts'));
      expect(text('video.m3u8'), contains('URI="key_0.bin"'));
    });

    test('the queue goes on being handed over, and a finished episode is put '
        'together before anybody returns', () async {
      final ids = [
        for (var e = 1; e <= 4; e++)
          await download('/$e/index.m3u8', episode: e),
      ];
      await _until(() => here(ids[0]) == 4 && here(ids[1]) == 4, 'two running');
      await leave();
      await _until(() => phone.handed.length == 2, 'the running ones');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(phone.handed.keys, unorderedEquals(ids.take(2)));

      await goHome();
      await _until(() => phone.handed.length == 4, 'the queued ones');
      expect(phone.files(ids[3]), hasLength(count));

      gate.complete();
      for (final file in phone.files(ids[2]).toList()) {
        expect(await phone.fetch(file), isTrue);
      }
      await phone.tell(DownloadBackgroundSession.channel, 'finished');
      expect(status(ids[2]), DownloadStatus.completed);
      whole(ids[2], '/3/index');
      expect(phone.handed.keys, unorderedEquals([ids[0], ids[1], ids[3]]));

      await comeBack();
      for (final id in ids) {
        await completed(id);
      }
    });

    test(
      'what the system gave up on is tried here, so the reason shows',
      () async {
        final id = await started('/v/index.m3u8');
        await leave();
        await _until(() => phone.files(id).isNotEmpty, 'the hand-over');
        await goHome();
        alive = false;
        phone.lost.add(id);
        await phone.tell(DownloadBackgroundSession.channel, 'finished');
        expect(status(id), DownloadStatus.failed);
        expect(repo.byId(id)!.failure, DownloadFailureKind.refused);
        expect(phone.starts, hasLength(1));
      },
    );

    test('slices are handed over only once the server has cut one', () async {
      final media = List.generate(4000, (i) => (i * 7) & 255);
      var cuts = false;
      handle = (r) async {
        if (r.uri.path.endsWith('.m3u8')) {
          r.response.write('#EXTM3U\n');
          for (var i = 0; i < 40; i++) {
            r.response.write('#EXTINF:4,\n#EXT-X-BYTERANGE:100@${i * 100}\n');
            r.response.write('main.ts\n');
          }
          return;
        }
        final m = RegExp(
          r'bytes=(\d+)-(\d+)',
        ).firstMatch(r.headers.value('range')!)!;
        final from = int.parse(m[1]!);
        if (from >= 400) await gate.future;
        if (cuts) r.response.statusCode = 206;
        r.response.add(
          cuts ? media.sublist(from, int.parse(m[2]!) + 1) : media,
        );
      };
      for (cuts in [false, true]) {
        final id = await download('/$cuts/index.m3u8', episode: cuts ? 1 : 2);
        await _until(
          () => File('${folder(id)}/seg_3.ts').existsSync(),
          'the first slices',
        );
        await leave();
        await goHome();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(phone.files(id), hasLength(cuts ? 36 : 0));
        if (cuts) {
          expect(phone.files(id).first['from'], 400);
          expect(phone.files(id).first['length'], 100);
        }
        await comeBack();
        gate.complete();
        await completed(id);
        expect(
          File('${folder(id)}/seg_39.ts').readAsBytesSync(),
          media.sublist(3900),
        );
        gate = Completer<void>();
      }
    });

    test('Wi-Fi only: the system is told, and away from Wi-Fi a finished '
        'episode completes while the other waits', () async {
      await hive.setDownloadWifiOnly(true);
      final one = await started('/1/index.m3u8', episode: 1);
      final two = await started('/2/index.m3u8', episode: 2);
      await leave();
      await _until(() => phone.handed.length == 2, 'the hand-over');
      expect(phone.starts[one], containsPair('wifiOnly', true));
      await goHome();
      gate.complete();
      for (final file in phone.files(one).toList()) {
        expect(await phone.fetch(file), isTrue);
      }

      network = 'mobile';
      hits.clear();
      await comeBack();
      await completed(one);
      await _until(() => repo.isWaitingForWifi, 'the wait for Wi-Fi');
      expect(status(two), DownloadStatus.pending);
      expect(hits, isEmpty);
    });

    test('a web page the system took for a segment is not asked of it again '
        'and again', () async {
      final id = await started('/v/index.m3u8');
      await leave();
      await _until(() => phone.files(id).isNotEmpty, 'the hand-over');
      await goHome();
      final serving = handle;
      handle = (r) async => r.uri.path.endsWith('-7.ts')
          ? r.response.write('<html>no</html>')
          : await serving(r);
      gate.complete();
      phone.onStart = (id) async {
        for (final file in phone.files(id).toList()) {
          await phone.fetch(file);
        }
        unawaited(phone.tell(DownloadBackgroundSession.channel, 'finished'));
      };
      await phone.onStart!(id);
      await _until(() => status(id) == DownloadStatus.failed, 'the failure');
      expect(repo.byId(id)!.failure, DownloadFailureKind.notMedia);
      expect(phone.calls.where((c) => c == 'start'), hasLength(1));
    });

    test('finished before Dart has let go of it, it still completes', () async {
      gate.complete();
      allowed = 0;
      gate = Completer<void>();
      phone.onStart = (id) async {
        if (!gate.isCompleted) gate.complete();
        for (final file in phone.files(id).toList()) {
          await phone.fetch(file);
        }
        unawaited(phone.tell(DownloadBackgroundSession.channel, 'finished'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      };
      final id = await download('/v/index.m3u8');
      await _until(() => hits.any((h) => h.endsWith('.ts')), 'a segment');
      await leave();
      await goHome();
      await completed(id);
      whole(id, '/v/index');
    });
  });

  test('pages of a chapter go over with the headers each one needs', () async {
    handle = (r) async {
      final index = int.parse(r.uri.path.split('/').last.split('.').first);
      if (index >= 2) await gate.future;
      if (r.headers.value('x-page') != '$index') {
        r.response.statusCode = 403;
        return;
      }
      r.response.add([0xff, 0xd8, index]);
    };
    final request = DownloadRequest.mangaChapter(
      contentUrl: 'https://site.test/manga',
      provider: 'p',
      title: 'Manga',
      chapterRef: 'c1',
      pageUrls: [for (var i = 0; i < 6; i++) '$_site/$i.jpg'],
      imageHeaders: [
        for (var i = 0; i < 6; i++) {'X-Page': '$i'},
      ],
    );
    await repo.enqueue(request);
    final id = request.id;
    await _until(
      () => File('${folder(id)}/p_001.jpg').existsSync(),
      'the first pages',
    );
    await leave();
    await _until(() => phone.files(id).isNotEmpty, 'the hand-over');
    expect(phone.files(id), hasLength(4));
    gate.complete();
    for (final file in phone.files(id).toList()) {
      expect(await phone.fetch(file), isTrue);
    }
    await goHome();
    hits.clear();
    await comeBack();
    await completed(id);
    expect(hits, isEmpty);
    expect((await repo.localMangaPages(id)), hasLength(6));
  });

  test('a page Dart had half of when it left is one page, not two', () async {
    final page = Uint8List.fromList([0xff, 0xd8, ...List.filled(2000, 7)]);
    handle = (r) async {
      r.response
        ..bufferOutput = false
        ..contentLength = page.length
        ..add(Uint8List.sublistView(page, 0, 1000));
      await r.response.flush();
      await gate.future;
      r.response.add(Uint8List.sublistView(page, 1000));
    };
    final request = DownloadRequest.mangaChapter(
      contentUrl: 'https://site.test/manga',
      provider: 'p',
      title: 'Manga',
      chapterRef: 'c1',
      pageUrls: [for (var i = 0; i < 3; i++) '$_site/$i.jpg'],
    );
    await repo.enqueue(request);
    final id = request.id;
    await _until(
      () => File('${folder(id)}/p_002.jpg.part').existsSync(),
      'half a page',
    );
    await leave();
    await _until(() => phone.files(id).length == 3, 'the hand-over');
    gate.complete();
    for (final file in phone.files(id).toList()) {
      expect(await phone.fetch(file), isTrue);
    }
    await goHome();
    await comeBack();
    await completed(id);
    final pages = await repo.localMangaPages(id);
    expect(
      [for (final p in pages) p.imageUrl.split('/').last],
      ['p_000.jpg', 'p_001.jpg', 'p_002.jpg'],
    );
  });
}
