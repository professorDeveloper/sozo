// What happens between "it is this one's turn" and the first byte: a link that
// has expired is asked for again, and a stop is a stop. The repository is the real one, against a
// real socket.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/detail/domain/entities/media_resolve_entity.dart';
import 'package:soplay/features/detail/domain/entities/video_source_entity.dart';
import 'package:soplay/features/detail/domain/usecases/get_pages_usecase.dart';
import 'package:soplay/features/detail/domain/usecases/resolve_media_usecase.dart';
import 'package:soplay/features/download/data/datasources/download_local_data_source.dart';
import 'package:soplay/features/download/data/datasources/download_native_data_source.dart';
import 'package:soplay/features/download/data/datasources/download_transfer_data_source.dart';
import 'package:soplay/features/download/data/repositories/download_repository_impl.dart';
import 'package:soplay/features/download/data/storage/download_storage.dart';
import 'package:soplay/features/download/domain/entities/download_failure.dart';
import 'package:soplay/features/download/domain/entities/download_request.dart';
import 'package:soplay/features/download/domain/entities/download_status.dart';
import 'package:soplay/features/download/domain/usecases/download_request_builder.dart';

TestDefaultBinaryMessenger get _messenger =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

class _Source implements ResolveMediaUseCase {
  final asked = <String>[];
  late MediaResolveEntity answer;
  Completer<void>? holds;

  @override
  Future<Result<MediaResolveEntity>> call({
    required String ref,
    required String provider,
    String? lang,
  }) async {
    asked.add('$provider $ref');
    await holds?.future;
    return Success(answer);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoPages implements GetPagesUseCase {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late HttpServer server;
  late String site;
  late DownloadRepositoryImpl repo;
  late _Source source;
  final hits = <String>[];

  /// Holds the answer to a picture until the test lets it go.
  Completer<void>? picture;

  /// Pictures the app has already shown, by address.
  final shown = <String, List<int>>{};

  /// What each path and query answers with; anything else is refused.
  final files = <String, Uint8List>{};

  Uint8List film(int seed) => Uint8List.fromList(
    List.generate(60000, (i) => (i * seed + (i >> 7)) & 255),
  );

  setUp(() async {
    HttpOverrides.global = null;
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    dir = await Directory.systemTemp.createTemp('sozo-start-');
    Hive.init('${dir.path}/hive');
    await Hive.openBox<dynamic>(AppConstants.authBox);
    await Hive.openBox<dynamic>(AppConstants.settingsBox);
    await Hive.openBox<dynamic>(AppConstants.downloadBox);
    final hive = HiveService();
    await hive.setDownloadLocation(dir.path);

    hits.clear();
    files.clear();
    shown.clear();
    picture = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    site = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      final range = request.headers.value('range');
      hits.add('${request.uri} ${range ?? ''}'.trim());
      if (request.uri.path == '/poster.jpg') {
        await picture?.future;
        request.response.add([1, 2, 3]);
        return request.response.close();
      }
      final bytes = files['${request.uri}'];
      final response = request.response;
      if (bytes == null) {
        response.statusCode = 403;
      } else {
        final from = range == null
            ? 0
            : int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
        if (range != null) {
          response.statusCode = 206;
          response.headers.set(
            'content-range',
            'bytes $from-${bytes.length - 1}/${bytes.length}',
          );
        }
        response.contentLength = bytes.length - from;
        response.add(Uint8List.sublistView(bytes, from));
      }
      await response.close();
    });

    _messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity'),
      (_) async => ['wifi'],
    );
    _messenger.setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );

    await getIt.reset();
    source = _Source();
    getIt.registerSingleton(
      DownloadRequestBuilder(resolve: source, getPages: _NoPages()),
    );
    repo = DownloadRepositoryImpl(
      local: DownloadLocalDataSource(),
      storage: DownloadStorage(),
      native: const DownloadNativeDataSource(),
      transfer: DownloadTransferDataSource(dio: Dio()),
      hive: hive,
      shownPicture: (url) async => shown[url],
    );
  });

  Future<void> until(bool Function() met, String what) async {
    final waited = Stopwatch()..start();
    while (!met()) {
      if (waited.elapsed.inSeconds > 20) fail('never happened: $what');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  tearDown(() async {
    await repo.clearAll();
    await until(() => repo.isIdle, 'the queue at rest');
    repo.dispose();
    await server.close(force: true);
    await getIt.reset();
    await Hive.close();
    await dir.delete(recursive: true);
    debugDefaultTargetPlatformOverride = null;
  });

  VideoSourceEntity mirror(String path, {int? height}) => VideoSourceEntity(
    quality: '${height ?? ''}',
    videoUrl: '$site$path',
    isDefault: false,
    accessible: true,
    height: height,
  );

  MediaResolveEntity answer(List<VideoSourceEntity> mirrors) =>
      MediaResolveEntity(
        videoUrl: mirrors.first.videoUrl,
        headers: const {'Referer': 'https://site.test/'},
        videoSources: mirrors,
      );

  Future<String> queue(
    String path, {
    String? ref,
    int? height,
    bool poster = false,
  }) async {
    final request = DownloadRequest.video(
      contentUrl: 'https://site.test/show',
      provider: 'p',
      title: 'Show',
      sourceUrl: '$site$path',
      videoHeight: height,
      thumbnailUrl: poster ? '$site/poster.jpg' : null,
      isSerial: true,
      episodeNumber: 10,
      mediaRef: ref,
    );
    await repo.enqueue(request);
    return request.id;
  }

  Future<void> settles(String id, DownloadStatus status) => until(
    () => repo.byId(id)?.status == status && repo.isIdle,
    '$status, but ${repo.byId(id)?.status} ${repo.byId(id)?.failureDetail}',
  );

  List<int> saved(String id) =>
      File('${dir.path}/downloads/$id/video.mp4').readAsBytesSync();

  group('the picture of a download', () {
    test('is the one the app has shown', () async {
      files['/film.mp4'] = film(3);
      shown['$site/poster.jpg'] = [9, 8, 7];
      final id = await queue('/film.mp4', poster: true);
      await settles(id, DownloadStatus.completed);

      final kept = repo.thumbnailPathOf(repo.byId(id)!)!;
      expect(File(kept).readAsBytesSync(), [9, 8, 7]);
      expect(hits, isNot(contains('/poster.jpg')));
    });

    test('is asked for when the app has not shown one', () async {
      files['/film.mp4'] = film(3);
      final id = await queue('/film.mp4', poster: true);
      await settles(id, DownloadStatus.completed);

      final kept = repo.thumbnailPathOf(repo.byId(id)!)!;
      expect(File(kept).readAsBytesSync(), [1, 2, 3]);
    });
  });

  group('a link that has expired', () {
    test('is asked for again, and the download finishes by itself', () async {
      files['/ep10.mp4?sign=new'] = film(3);
      source.answer = answer([mirror('/ep10.mp4?sign=new')]);

      final id = await queue('/ep10.mp4?sign=old', ref: 'ep-10');
      await settles(id, DownloadStatus.failed);
      expect(repo.byId(id)!.failure, DownloadFailureKind.refused);

      await settles(id, DownloadStatus.completed);
      expect(source.asked, ['p ep-10']);
      expect(hits, ['/ep10.mp4?sign=old', '/ep10.mp4?sign=new']);
      expect(saved(id), files['/ep10.mp4?sign=new']);
    });

    test('goes on from the bytes it has when it is the same file', () async {
      final bytes = files['/ep10.mp4?sign=new'] = film(3);
      source.answer = answer([mirror('/ep10.mp4?sign=new')]);
      final id = await queue('/ep10.mp4?sign=old', ref: 'ep-10');
      await settles(id, DownloadStatus.failed);
      File('${dir.path}/downloads/$id/video.mp4.part')
        ..createSync(recursive: true)
        ..writeAsBytesSync(Uint8List.sublistView(bytes, 0, 20000));

      await repo.retry(id);
      await settles(id, DownloadStatus.completed);
      expect(hits.last, '/ep10.mp4?sign=new bytes=20000-');
      expect(saved(id), bytes);
    });

    test('starts over on another mirror, of the height picked', () async {
      files['/b/480.mp4'] = film(5);
      files['/b/1080.mp4'] = film(7);
      source.answer = answer([
        mirror('/b/1080.mp4', height: 1080),
        mirror('/b/480.mp4', height: 480),
      ]);
      final id = await queue('/a/480.mp4', ref: 'ep-10', height: 480);
      await settles(id, DownloadStatus.failed);
      File('${dir.path}/downloads/$id/video.mp4.part')
        ..createSync(recursive: true)
        ..writeAsBytesSync(Uint8List.sublistView(film(3), 0, 20000));

      await repo.retry(id);
      await settles(id, DownloadStatus.completed);
      expect(hits.last, '/b/480.mp4');
      expect(saved(id), files['/b/480.mp4']);
    });

    test('is not asked for without end', () async {
      source.answer = answer([mirror('/ep10.mp4?sign=new')]);
      final id = await queue('/ep10.mp4?sign=old', ref: 'ep-10');
      await settles(id, DownloadStatus.failed);
      for (var i = 0; i < 2; i++) {
        expect(repo.byId(id)!.canAutoRetry, isTrue);
        await repo.resume(id);
        await settles(id, DownloadStatus.failed);
      }
      expect(repo.byId(id)!.canAutoRetry, isFalse);
      expect(source.asked, hasLength(2));
    });

    test('waits for the viewer when nobody knows how to ask', () async {
      final id = await queue('/ep10.mp4?sign=old');
      await settles(id, DownloadStatus.failed);
      expect(repo.byId(id)!.canAutoRetry, isFalse);
      await repo.retry(id);
      await settles(id, DownloadStatus.failed);
      expect(source.asked, isEmpty);
    });
  });

  /// A master with two qualities of two segments each, all of it there but the
  /// second segment of the small one.
  void playlists(String query) {
    Uint8List text(String s) => Uint8List.fromList(utf8.encode(s));
    files['/m.m3u8$query'] = text(
      '#EXTM3U\n'
      '#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=854x480\n480.m3u8\n'
      '#EXT-X-STREAM-INF:BANDWIDTH=4000000,RESOLUTION=1920x1080\n1080.m3u8\n',
    );
    for (final (i, height) in [480, 1080].indexed) {
      files['/$height.m3u8'] = text(
        '#EXTM3U\n#EXTINF:4,\n$height-0.ts\n#EXTINF:4,\n$height-1.ts\n',
      );
      files['/$height-0.ts'] = film(3 + i);
      files['/$height-1.ts'] = film(7 + i);
    }
    files.remove('/480-1.ts');
  }

  List<int> segment(String id, int i) =>
      File('${dir.path}/downloads/$id/seg_$i.ts').readAsBytesSync();

  group('downloaded again', () {
    for (final paused in [false, true]) {
      test('in another quality, a ${paused ? 'paused' : 'failed'} one starts '
          'from nothing', () async {
        final id = await queue('/a/480.mp4', height: 480);
        await settles(id, DownloadStatus.failed);
        File('${dir.path}/downloads/$id/video.mp4.part')
          ..createSync(recursive: true)
          ..writeAsBytesSync(Uint8List.sublistView(film(3), 0, 20000));
        if (paused) await repo.pause(id);

        files['/a/1080.mp4'] = film(5);
        await queue('/a/1080.mp4', height: 1080);
        await settles(id, DownloadStatus.completed);
        expect(hits.last, '/a/1080.mp4');
        expect(saved(id), files['/a/1080.mp4']);
      });
    }

    test('the same file goes on from the bytes it has', () async {
      final id = await queue('/ep10.mp4?sign=old', height: 480);
      await settles(id, DownloadStatus.failed);
      final bytes = files['/ep10.mp4?sign=new'] = film(3);
      File('${dir.path}/downloads/$id/video.mp4.part')
        ..createSync(recursive: true)
        ..writeAsBytesSync(Uint8List.sublistView(bytes, 0, 20000));

      await queue('/ep10.mp4?sign=new', height: 480);
      await settles(id, DownloadStatus.completed);
      expect(hits.last, '/ep10.mp4?sign=new bytes=20000-');
      expect(saved(id), bytes);
    });

    test('in another quality of one playlist, no segment is kept', () async {
      playlists('');
      final id = await queue('/m.m3u8', height: 480);
      await settles(id, DownloadStatus.failed);
      expect(segment(id, 0), files['/480-0.ts']);

      await queue('/m.m3u8', height: 1080);
      await settles(id, DownloadStatus.completed);
      expect(segment(id, 0), files['/1080-0.ts']);
      expect(segment(id, 1), files['/1080-1.ts']);
    });
  });

  test(
    'a playlist under a new signature stays in the quality picked',
    () async {
      playlists('?s=old');
      source.answer = answer([mirror('/m.m3u8?s=new', height: 1080)]);
      final id = await queue('/m.m3u8?s=old', ref: 'ep-10', height: 480);
      await settles(id, DownloadStatus.failed);

      playlists('?s=new');
      files['/480-1.ts'] = film(7);
      hits.clear();
      await repo.retry(id);
      await settles(id, DownloadStatus.completed);
      expect(hits, ['/m.m3u8?s=new', '/480.m3u8', '/480-1.ts']);
      expect(repo.byId(id)!.videoHeight, 480);
    },
  );

  group('on Android', () {
    final started = <Map<Object?, Object?>>[];
    final states = <String, Map<String, Object?>>{};

    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      started.clear();
      states.clear();
      _messenger.setMockMethodCallHandler(
        const MethodChannel('soplay/downloads'),
        (call) async {
          final args = (call.arguments as Map?) ?? const {};
          switch (call.method) {
            case 'startDownload':
              started.add(args);
              return true;
            case 'getDownloadStates':
              return jsonEncode(states);
            case 'removeDownloadState':
              states.remove(args['id']);
          }
          return null;
        },
      );
    });

    for (final (status, other) in [
      ('failed', false),
      ('paused', false),
      ('failed', true),
    ]) {
      test('what the service says of a $status run does not stop the next'
          '${other ? ', of another file' : ''}', () async {
        final id = await queue('/480.m3u8', height: 480);
        await until(() => started.isNotEmpty && repo.isIdle, 'the start');
        states[id] = {
          'id': id,
          'status': status,
          'localPath': '/x/downloads/$id/index.m3u8',
          'error': status == 'failed' ? 'HTTP 404' : null,
        };
        await until(
          () => repo.byId(id)!.status.name == status,
          'the row $status',
        );

        picture = Completer<void>();
        started.clear();
        await queue(
          other ? '/1080.mp4' : '/480.m3u8',
          height: other ? 1080 : 480,
          poster: true,
        );
        // Longer than it takes to ask the service again.
        await Future<void>.delayed(const Duration(milliseconds: 2500));
        picture!.complete();
        await until(() => repo.isIdle, 'the queue at rest');
        expect(started, hasLength(1));
        expect(
          started.single['localPath'],
          endsWith(other ? '$id/video.mp4' : '$id/index.m3u8'),
        );
      });
    }
  });

  group('stopped while it is being got ready', () {
    setUp(() {
      files['/ep10.mp4'] = film(3);
      picture = Completer<void>();
    });

    Future<String> gettingReady() async {
      final id = await queue('/ep10.mp4', poster: true);
      await until(() => hits.contains('/poster.jpg'), 'the poster asked for');
      return id;
    }

    Future<void> goOn() async {
      picture!.complete();
      await until(() => repo.isIdle, 'the queue at rest');
    }

    test('a paused download stays paused', () async {
      final id = await gettingReady();
      await repo.pause(id);
      await goOn();
      expect(repo.byId(id)!.status, DownloadStatus.paused);
      expect(hits, ['/poster.jpg']);

      await repo.resume(id);
      await settles(id, DownloadStatus.completed);
    });

    test('a removed download does not come back', () async {
      final id = await gettingReady();
      await repo.remove(id);
      await goOn();
      expect(repo.byId(id), isNull);
      expect(hits, ['/poster.jpg']);
      expect(Directory('${dir.path}/downloads/$id').existsSync(), isFalse);
    });

    test('a cancelled download stays cancelled', () async {
      final id = await gettingReady();
      await repo.cancel(id);
      await goOn();
      expect(repo.byId(id)!.status, DownloadStatus.failed);
      expect(hits, ['/poster.jpg']);
    });

    test('paused and resumed, it downloads once', () async {
      final id = await gettingReady();
      await repo.pause(id);
      await repo.resume(id);
      expect(repo.byId(id)!.status, DownloadStatus.pending);
      await goOn();
      await settles(id, DownloadStatus.completed);
      expect(hits, ['/poster.jpg', '/ep10.mp4']);
    });

    test('a pause while the source is asked keeps what is on disk', () async {
      files.clear();
      picture = null;
      source.answer = answer([mirror('/b/ep10.mp4')]);
      final id = await queue('/ep10.mp4', ref: 'ep-10');
      await settles(id, DownloadStatus.failed);
      final part = File('${dir.path}/downloads/$id/video.mp4.part')
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);

      source.holds = Completer<void>();
      await repo.retry(id);
      await until(() => source.asked.isNotEmpty, 'the source asked');
      await repo.pause(id);
      source.holds!.complete();
      await until(() => repo.isIdle, 'the queue at rest');
      expect(repo.byId(id)!.status, DownloadStatus.paused);
      expect(part.existsSync(), isTrue);
    });
  });
}
