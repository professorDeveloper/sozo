import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/player/download_server.dart';
import 'package:soplay/core/player/media_controller.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory folder;
  late DownloadServer server;
  final segment = Uint8List.fromList([
    for (var i = 0; i < 5000; i++) i % 188 == 0 ? 0x47 : i & 0xff,
  ]);

  setUp(() async {
    HttpOverrides.global = null;
    root = await Directory.systemTemp.createTemp('served');
    folder = await Directory(
      '${root.path}/downloads/abc',
    ).create(recursive: true);
    await File('${folder.path}/index.m3u8').writeAsString(
      '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key_0.bin"\n'
      '#EXTINF:2,\nseg_0.ts\n#EXT-X-ENDLIST\n',
    );
    await File('${folder.path}/seg_0.ts').writeAsBytes(segment);
    await File(
      '${folder.path}/key_0.bin',
    ).writeAsBytes(List.generate(16, (i) => i));
    await File('${folder.path}/item.json').writeAsString('{"sourceUrl":"x"}');
    server = DownloadServer();
  });

  tearDown(() async {
    await server.dispose();
    await root.delete(recursive: true);
  });

  Future<String> open() => server.open('${folder.path}/index.m3u8');

  test('the playlist, its key and its segments come from the folder', () async {
    final url = await open();
    expect(Uri.parse(url).host, '127.0.0.1');
    expect(server.server!.address, InternetAddress.loopbackIPv4);

    final playlist = await _get(url);
    expect(playlist.status, 200);
    expect(playlist.type, 'application/vnd.apple.mpegurl');
    expect(utf8.decode(playlist.body), contains('seg_0.ts'));

    final key = await _get(_beside(url, 'key_0.bin'));
    expect(key.type, 'application/octet-stream');
    expect(key.body, List.generate(16, (i) => i));

    final media = await _get(_beside(url, 'seg_0.ts'));
    expect(media.type, 'video/mp2t');
    expect(media.body, segment);
  });

  test('byte ranges are answered as the player asks for them', () async {
    final url = _beside(await open(), 'seg_0.ts');

    final probe = await _get(url, range: 'bytes=0-1');
    expect(probe.status, 206);
    expect(probe.contentRange, 'bytes 0-1/5000');
    expect(probe.body, segment.sublist(0, 2));

    final rest = await _get(url, range: 'bytes=4000-');
    expect(rest.contentRange, 'bytes 4000-4999/5000');
    expect(rest.body, segment.sublist(4000));

    final long = await _get(url, range: 'bytes=4990-9999');
    expect(long.body, segment.sublist(4990));

    final last = await _get(url, range: 'bytes=-10');
    expect(last.body, segment.sublist(4990));

    final past = await _get(url, range: 'bytes=5000-');
    expect(past.status, 416);
    expect(past.contentRange, 'bytes */5000');

    final head = await _get(url, method: 'HEAD');
    expect(head.length, 5000);
    expect(head.body, isEmpty);
  });

  test('nothing outside the download is given out', () async {
    await File('${root.path}/downloads/secret.ts').writeAsString('secret');
    await Link(
      '${folder.path}/seg_9.ts',
    ).create('${root.path}/downloads/secret.ts');
    await Directory('${folder.path}/dir.ts').create();
    final url = await open();
    final base = url.substring(0, url.lastIndexOf('/'));
    for (final path in [
      '$base/..%2Fsecret.ts',
      '$base/%2E%2E/secret.ts',
      '$base/sub/seg_0.ts',
      '$base/seg_9.ts',
      '$base/dir.ts',
      '$base/item.json',
      '$base/',
      '${Uri.parse(url).origin}/saved//index.m3u8',
      '${Uri.parse(url).origin}/saved/0000/index.m3u8',
    ]) {
      expect((await _get(path)).status, 404, reason: path);
    }
    expect((await _get(url, method: 'POST')).status, 404);
  });

  test('a segment says what it is, whatever its name', () async {
    Future<_Answer> answer(List<int> bytes) async {
      await File('${folder.path}/seg_1.ts').writeAsBytes(bytes);
      return _get(_beside(await open(), 'seg_1.ts'));
    }

    final boxed = await answer([0, 0, 0, 24, ...ascii.encode('styp'), 1, 2]);
    expect(boxed.type, 'video/mp4');
    expect(
      (await answer([0xff, 0xf1, 0x50, 0x80, 1, 2, 3, 4])).type,
      'audio/aac',
    );

    // Kept as the source sent it: the stream behind a picture.
    final wrapped = await answer([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
      0, 0, 0, 0, ...ascii.encode('IEND'), 1, 2, 3, 4,
      ...segment,
    ]);
    expect(wrapped.type, 'video/mp2t');
    expect(wrapped.body, segment);
  });

  test('a new download takes the place of the one before', () async {
    final first = await open();
    final second = await open();
    expect((await _get(first)).status, 404);
    expect((await _get(second)).status, 200);

    // The old player is let go of after the new one has started.
    await server.close(first);
    expect((await _get(second)).status, 200);

    await server.close(second);
    await expectLater(_get(second), throwsA(isA<SocketException>()));
  });

  test('back from a suspension, the same address answers again', () async {
    final url = await open();
    await server.server!.close(force: true);
    await expectLater(_get(url), throwsA(isA<SocketException>()));

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect((await _get(url)).status, 200);
  });

  test('the player lets go of the folder when it is done with', () async {
    final url = await open();
    final player = PlayerController.servedHls(
      Uri.parse(url),
      onDisposed: () => server.close(url),
    );
    expect((await _get(url)).status, 200);
    await player.dispose();
    await pumpEventQueue();
    await expectLater(_get(url), throwsA(isA<SocketException>()));
  });

  test('a lost socket does not stop the next download', () async {
    await open();
    await server.server!.close(force: true);
    expect((await _get(await open())).status, 200);
  });
}

String _beside(String url, String name) =>
    '${url.substring(0, url.lastIndexOf('/'))}/$name';

typedef _Answer = ({
  int status,
  String? type,
  String? contentRange,
  int length,
  List<int> body,
});

Future<_Answer> _get(String url, {String method = 'GET', String? range}) async {
  final client = HttpClient();
  try {
    final request = await client.openUrl(method, Uri.parse(url));
    if (range != null) request.headers.set('range', range);
    final response = await request.close();
    final body = <int>[];
    await response.forEach(body.addAll);
    return (
      status: response.statusCode,
      type: response.headers.value('content-type'),
      contentRange: response.headers.value('content-range'),
      length: response.contentLength,
      body: body,
    );
  } finally {
    client.close(force: true);
  }
}
