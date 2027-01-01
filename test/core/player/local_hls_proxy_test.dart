import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/player/local_hls_proxy.dart';

void main() {
  group('LocalHlsProxy', () {
    late _MockUpstream upstream;
    late LocalHlsProxy proxy;
    late Dio dio;

    setUp(() async {
      upstream = await _MockUpstream.start();
      dio = Dio(BaseOptions(validateStatus: (_) => true));
      proxy = LocalHlsProxy(dio);
    });

    tearDown(() async {
      await proxy.dispose();
      await upstream.close();
      dio.close(force: true);
    });

    test(
      'manual HLS quality keeps audio and removes the lower video ladder',
      () async {
        upstream.respond(
          path: '/master.m3u8',
          contentType: 'application/vnd.apple.mpegurl',
          body:
              '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",URI="audio.m3u8"\n'
              '#EXT-X-STREAM-INF:BANDWIDTH=12000000,RESOLUTION=1280x720,AUDIO="a"\n720.m3u8\n'
              '#EXT-X-STREAM-INF:BANDWIDTH=1000000,RESOLUTION=854x480,AUDIO="a"\n480.m3u8\n',
        );
        final url = await proxy.register(
          upstreamUrl: '${upstream.origin}/master.m3u8',
          headers: const {'Referer': 'https://embed.test/'},
          hlsHeight: 720,
          keepOriginHeaders: true,
        );
        final body = await _httpGetString(url);
        expect(body, contains('720.m3u8'));
        expect(body, isNot(contains('480.m3u8')));
        expect(body, contains('audio.m3u8'));
        expect(
          upstream.lastHeaders!['referer'],
          contains('https://embed.test/'),
        );
      },
    );

    group('the socket iOS takes from a suspended app', () {
      Future<String> playlist() {
        upstream.respond(
          path: '/a.m3u8',
          contentType: 'application/vnd.apple.mpegurl',
          body: '#EXTM3U\n#EXTINF:5,\nseg.ts\n',
        );
        return proxy.register(
          upstreamUrl: '${upstream.origin}/a.m3u8',
          headers: const {},
        );
      }

      test('the next stream opens all the same', () async {
        await playlist();
        await proxy.debugLoseSocket();
        expect(await _httpGetString(await playlist()), contains('#EXTM3U'));
      });

      test('an address given out before is answered again', () async {
        final url = await playlist();
        await proxy.debugLoseSocket();
        await proxy.wake();
        expect(await _httpGetString(url), contains('#EXTM3U'));
      });

      test('a quality row on an older port is led to the new one', () async {
        final url = await playlist();
        final old = url.replaceFirst(':${proxy.debugPort}/', ':1/');
        await proxy.debugLoseSocket();
        expect(LocalHlsProxy.isAddress(old), isTrue);
        expect(
          await _httpGetString(await proxy.reach(old)),
          contains('#EXTM3U'),
        );
      });

      test('two streams waking it at once share one server', () async {
        await playlist();
        await proxy.debugLoseSocket();
        final urls = await Future.wait([playlist(), playlist()]);
        expect(Uri.parse(urls[0]).port, Uri.parse(urls[1]).port);
        for (final url in urls) {
          expect(await _httpGetString(url), contains('#EXTM3U'));
        }
      });
    });

    test('a playlist served as plain text is still rewritten', () async {
      upstream.respond(
        path: '/master.txt',
        contentType: 'text/plain',
        body: '#EXTM3U\n#EXTINF:5,\n${upstream.origin}/seg.ts\n',
      );
      final url = await proxy.register(
        upstreamUrl: '${upstream.origin}/master.txt',
        headers: const {'Referer': 'https://embed.test/'},
        keepOriginHeaders: true,
      );
      final body = await _httpGetString(url);
      expect(
        body,
        isNot(contains(upstream.origin)),
        reason: 'A segment address left as it was goes out with no headers',
      );
    });

    test('a segment disguised as a web page passes through whole', () async {
      upstream.respond(
        path: '/page-1.html',
        contentType: 'text/html',
        body: 'G@-not-a-playlist-${'x' * 5000}',
      );
      final url = await proxy.register(
        upstreamUrl: '${upstream.origin}/page-1.html',
        headers: const {'Referer': 'https://embed.test/'},
        keepOriginHeaders: true,
      );
      final body = await _httpGetString(url);
      expect(body.length, 18 + 5000);
      expect(body, startsWith('G@-not-a-playlist-'));
    });

    test(
      'image-wrapped TS segments use relay but playlists stay on device',
      () async {
        const segment =
            'https://p16-ad-site-sign-sg.tiktokcdn.com/ad-site-i18n-sg/a.image?x-signature=a%2Bb';
        upstream.respond(
          path: '/master.m3u8',
          contentType: 'application/vnd.apple.mpegurl',
          body: '#EXTM3U\n#EXTINF:10,\n$segment\n#EXT-X-ENDLIST\n',
        );
        final url = await proxy.register(
          upstreamUrl: '${upstream.origin}/master.m3u8',
          headers: const {},
        );
        final body = await _httpGetString(url);
        final target = Uri.parse(
          body.split('\n').firstWhere((line) => line.startsWith('https://')),
        );
        expect(target.path, '/api/contents/media-segment');
        expect(target.queryParameters['url'], segment);
      },
    );

    test(
      'a full-screen ad spliced into a playlist never reaches the player',
      () async {
        upstream.respond(
          path: '/v.m3u8',
          contentType: 'application/vnd.apple.mpegurl',
          body:
              '#EXTM3U\n#EXT-X-TARGETDURATION:8\n#EXTINF:4.0,\nfilm1.ts\n'
              '#EXT-X-DISCONTINUITY\n#EXTINF:3.0,\n/v8/abc/segment_0001.ts\n'
              '#EXTINF:3.0,\n/v8/abc/segment_0002.ts\n'
              '#EXT-X-DISCONTINUITY\n#EXTINF:4.0,\nfilm2.ts\n#EXT-X-ENDLIST\n',
        );
        final url = await proxy.register(
          upstreamUrl: '${upstream.origin}/v.m3u8',
          headers: const {},
          dropSegments: r'^/v\d+/abc/',
        );
        final text = (await dio.get<String>(url)).data!;
        expect(text, isNot(contains('segment_')));
        expect(RegExp('#EXTINF').allMatches(text), hasLength(2));
        expect(RegExp('film[12].ts').allMatches(text), hasLength(2));
        expect(
          RegExp('#EXT-X-DISCONTINUITY').allMatches(text),
          hasLength(1),
          reason: 'The film still jumps there, once',
        );
      },
    );

    test(
      'a segment wrapped in an image reaches the player as bare TS',
      () async {
        final ts = List<int>.generate(
          188 * 3,
          (i) => i % 188 == 0 ? 0x47 : 0x11,
        );
        upstream.respondBytes(
          path: '/file-tiktok_1.png',
          contentType: 'image/png',
          body: [..._tinyPng, ...List.filled(37, 0xFF), ...ts],
        );
        final url = await proxy.register(
          upstreamUrl: '${upstream.origin}/v.m3u8',
          headers: const {},
        );
        final res = await dio.get<List<int>>(
          url.replaceFirst('/v.m3u8', '/file-tiktok_1.png'),
          options: Options(responseType: ResponseType.bytes),
        );
        expect(res.data, ts);
        expect(res.headers.value('content-type'), 'video/mp2t');
      },
    );

    test(
      'a wrapped segment opened with a Range from the top is unwrapped too',
      () async {
        final ts = List<int>.generate(
          188 * 3,
          (i) => i % 188 == 0 ? 0x47 : 0x11,
        );
        final file = [..._tinyPng, ...List.filled(37, 0xFF), ...ts];
        upstream.respondBytes(
          path: '/file-tiktok_2.png',
          status: 206,
          contentType: 'image/png',
          headers: {
            'content-range': 'bytes 0-${file.length - 1}/${file.length}',
          },
          body: file,
        );
        final url = await proxy.register(
          upstreamUrl: '${upstream.origin}/v.m3u8',
          headers: const {},
        );
        final res = await dio.get<List<int>>(
          url.replaceFirst('/v.m3u8', '/file-tiktok_2.png'),
          options: Options(
            responseType: ResponseType.bytes,
            headers: {'Range': 'bytes=0-'},
          ),
        );
        // The open-ended range is answered as a 206 over the unwrapped bytes,
        // not as a 200 carrying them: a 200 in reply to a Range is what
        // AVPlayer gives up on, and the length it is given has to be the TS
        // left after the picture rather than the upstream file's.
        expect(res.statusCode, 206);
        expect(
          res.headers.value('content-range'),
          'bytes 0-${ts.length - 1}/${ts.length}',
        );
        expect(res.data, ts);
      },
    );

    test('a real picture passes through untouched', () async {
      upstream.respondBytes(
        path: '/poster.png',
        contentType: 'image/png',
        body: _tinyPng,
      );
      final url = await proxy.register(
        upstreamUrl: '${upstream.origin}/v.m3u8',
        headers: const {},
      );
      final res = await dio.get<List<int>>(
        url.replaceFirst('/v.m3u8', '/poster.png'),
        options: Options(responseType: ResponseType.bytes),
      );
      expect(res.data, _tinyPng);
    });

    test('does not forward Origin to upstream', () async {
      upstream.respond(
        path: '/cdn/manifest/video/x.m3u8',
        contentType: 'application/vnd.apple.mpegurl',
        body: '#EXTM3U\n#EXT-X-VERSION:3\n',
      );

      final loopback = await proxy.register(
        upstreamUrl:
            '${upstream.origin}/cdn/manifest/video/x.m3u8?sec=token123',
        headers: {
          'User-Agent': 'Mozilla/5.0 (Linux; Android 13)',
          'Referer': 'https://www.dailymotion.com/',
          'Origin': 'https://www.dailymotion.com',
        },
      );

      final body = await _httpGetString(loopback);
      expect(body, contains('#EXTM3U'));

      final received = upstream.lastHeaders;
      expect(received, isNotNull);
      expect(
        received!.containsKey('origin'),
        isFalse,
        reason: 'Origin must be stripped before sending upstream',
      );
      expect(
        received.containsKey('referer'),
        isFalse,
        reason: 'Referer must be stripped before sending upstream',
      );
      expect(received['user-agent'], contains('Android'));
    });

    test('keeps Origin and Referer when the caller asks — the preview '
        'must send what the player sends', () async {
      upstream.respond(
        path: '/cdn/v.m3u8',
        contentType: 'application/vnd.apple.mpegurl',
        body: '#EXTM3U\n',
      );

      final loopback = await proxy.register(
        upstreamUrl: '${upstream.origin}/cdn/v.m3u8',
        headers: const {
          'User-Agent': 'test',
          'Referer': 'https://megaplay.buzz/',
          'Origin': 'https://megaplay.buzz',
        },
        keepOriginHeaders: true,
      );

      expect(await _httpGetString(loopback), contains('#EXTM3U'));
      expect(upstream.lastHeaders!['referer'], 'https://megaplay.buzz/');
      expect(upstream.lastHeaders!['origin'], 'https://megaplay.buzz');
    });

    test('rewrites same-host playlist URIs to loopback paths', () async {
      upstream.respond(
        path: '/cdn/manifest/video/x.m3u8',
        contentType: 'application/vnd.apple.mpegurl',
        body:
            '#EXTM3U\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=800000\n'
            '${upstream.origin}/cdn/manifest/video/variant_low.m3u8?sec=tok\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=2000000\n'
            'variant_high.m3u8\n',
      );

      final loopback = await proxy.register(
        upstreamUrl: '${upstream.origin}/cdn/manifest/video/x.m3u8?sec=tok',
        headers: const {'User-Agent': 'test'},
      );

      final body = await _httpGetString(loopback);

      final loopbackUri = Uri.parse(loopback);
      final base = '/hls/${loopbackUri.pathSegments[1]}';
      expect(
        body,
        contains('$base/cdn/manifest/video/variant_low.m3u8?sec=tok'),
      );
      expect(body, contains('$base/cdn/manifest/video/variant_high.m3u8'));
    });

    test('a key elsewhere on the host is asked for where it is', () async {
      upstream
        ..respond(
          path: '/playlist/7',
          contentType: 'application/vnd.apple.mpegurl',
          body:
              '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="/storage/enc.key"\n'
              '#EXTINF:5,\nseg.ts\n',
        )
        ..respond(
          path: '/storage/enc.key',
          contentType: 'application/octet-stream',
          body: '0123456789abcdef',
        );
      final url = await proxy.register(
        upstreamUrl: '${upstream.origin}/playlist/7?rendition=480p',
        headers: const {},
      );
      final body = await _httpGetString(url);
      final key = RegExp('URI="([^"]+)"').firstMatch(body)!.group(1)!;
      expect(
        await _httpGetString(Uri.parse(url).resolve(key).toString()),
        '0123456789abcdef',
      );
      expect(
        body,
        contains(RegExp(r'^/hls/[a-f0-9]+/playlist/seg\.ts$', multiLine: true)),
      );
    });

    test('rewrites cross-host segment URIs into base64 _h/ form', () async {
      const altAuthority = 'vod3.dmcdn.net';
      upstream.respond(
        path: '/cdn/manifest/video/x.m3u8',
        contentType: 'application/vnd.apple.mpegurl',
        body:
            '#EXTM3U\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=1000000\n'
            'https://$altAuthority/seg/720p.m3u8?t=1\n',
      );

      final loopback = await proxy.register(
        upstreamUrl: '${upstream.origin}/cdn/manifest/video/x.m3u8',
        headers: const {'User-Agent': 'test'},
      );

      final body = await _httpGetString(loopback);
      final expectedTag = base64UrlEncode(
        utf8.encode(altAuthority),
      ).replaceAll('=', '');
      expect(body, contains('/_h/$expectedTag/seg/720p.m3u8?t=1'));
    });

    test('forwards binary segment bytes verbatim', () async {
      final segmentBytes = List<int>.generate(256, (i) => i % 256);
      upstream.respond(
        path: '/cdn/manifest/video/x.m3u8',
        contentType: 'application/vnd.apple.mpegurl',
        body: '#EXTM3U\nseg0.ts\n',
      );
      upstream.respondBytes(
        path: '/cdn/manifest/video/seg0.ts',
        contentType: 'video/MP2T',
        body: segmentBytes,
      );

      final loopback = await proxy.register(
        upstreamUrl: '${upstream.origin}/cdn/manifest/video/x.m3u8',
        headers: const {'User-Agent': 'test'},
      );

      final manifestBody = await _httpGetString(loopback);
      final loopbackUri = Uri.parse(loopback);
      final sid = loopbackUri.pathSegments[1];
      expect(manifestBody, contains('/hls/$sid/cdn/manifest/video/seg0.ts'));

      final base = 'http://127.0.0.1:${loopbackUri.port}';
      final segBytes = await _httpGetBytes(
        '$base/hls/$sid/cdn/manifest/video/seg0.ts',
      );
      expect(segBytes, equals(segmentBytes));
    });

    test('forwards range requests and preserves 206 response', () async {
      final segmentBytes = List<int>.generate(10, (i) => i + 10);
      upstream.respondBytes(
        path: '/cdn/manifest/video/seg0.ts',
        status: 206,
        contentType: 'video/MP2T',
        headers: const {
          'content-range': 'bytes 10-19/100',
          'accept-ranges': 'bytes',
          'content-length': '10',
        },
        body: segmentBytes,
      );

      final loopback = await proxy.register(
        upstreamUrl: '${upstream.origin}/cdn/manifest/video/x.m3u8',
        headers: const {'User-Agent': 'test'},
      );
      final loopbackUri = Uri.parse(loopback);
      final sid = loopbackUri.pathSegments[1];
      final base = 'http://127.0.0.1:${loopbackUri.port}';

      final response = await _httpGetBytesWithHeaders(
        '$base/hls/$sid/cdn/manifest/video/seg0.ts',
        headers: const {'Range': 'bytes=10-19'},
      );

      expect(upstream.lastHeaders?['range'], 'bytes=10-19');
      expect(response.statusCode, 206);
      expect(response.headers['content-range'], 'bytes 10-19/100');
      expect(response.headers['accept-ranges'], 'bytes');
      expect(response.bytes, equals(segmentBytes));
    });

    test('applies uzmovi rc4 transform per upstream request', () async {
      final menuData = base64.encode(utf8.encode('menu-data'));
      upstream.respondWhere(
        matches: (uri) {
          final parts = uri.pathSegments;
          return parts.length == 2 &&
              parts[0].length == 30 &&
              parts[1].length == 14 &&
              parts[1].endsWith('.mpd');
        },
        contentType: 'application/vnd.apple.mpegurl',
        body: '#EXTM3U\nseg0.ts\n',
      );

      final loopback = await proxy.register(
        upstreamUrl: '${upstream.origin}/live/show/index.m3u8',
        headers: const {
          'User-Agent': 'Mozilla/5.0 (Linux; Android 13)',
          'Origin': 'https://uzmovi.net',
          'Referer': 'https://uzmovi.net/movie.html',
        },
        localProxy: {
          'transform': 'uzmovi-rc4-v1',
          'targetHost': Uri.parse(upstream.origin).host,
        },
        requestTransform: {
          'type': 'uzmovi-rc4-v1',
          'pageHost': 'uzmovi.net',
          'menuData': menuData,
          'randomPath': {'first': 30, 'second': 10, 'extension': '.mpd'},
          'headerNames': {
            'deviceId': 'X-ATT-DeviceId',
            'match': 'X-Match',
            'path': 'X-Path',
          },
        },
      );

      final body = await _httpGetString(loopback);
      final loopbackUri = Uri.parse(loopback);
      final sid = loopbackUri.pathSegments[1];
      expect(body, contains('/hls/$sid/live/show/seg0.ts'));

      final received = upstream.lastHeaders;
      expect(received, isNotNull);
      expect(received!['origin'], 'https://uzmovi.net');
      expect(received['referer'], 'https://uzmovi.net/movie.html');
      expect(
        received['x-att-deviceid'],
        base64.encode(_rc4Bytes('movie', base64.decode(menuData))),
      );
      expect(received['x-path']?.length, 40);

      final matchHeader = received['x-match'];
      expect(matchHeader, isNotNull);
      final decodedMatch = utf8.decode(
        _rc4Bytes('uzmovi.net', base64.decode(matchHeader!)),
      );
      final matchJson = jsonDecode(decodedMatch) as Map<String, dynamic>;
      expect(matchJson['path'], '/live/show/index.m3u8');
      expect(matchJson['time'], isA<num>());
      expect(upstream.lastUri?.path, isNot('/live/show/index.m3u8'));
    });

    test('percent-encodes spaces in loopback + rewritten paths', () async {
      // uzdown paths contain literal spaces (".../uzmovi.com kichina .../…").
      // The player URL and every rewritten manifest URL must be percent-encoded
      // or desktop libmpv refuses to open them (mobile players tolerate spaces).
      // The proxy always fetches upstream with the encoded path, so the mock
      // routes are keyed encoded; the manifest BODY keeps a raw space to prove
      // the rewrite encodes it.
      upstream.respond(
        path: '/live/movie%20hd/index.m3u8',
        contentType: 'application/vnd.apple.mpegurl',
        body: '#EXTM3U\nseg 0.ts\n',
      );
      upstream.respondBytes(
        path: '/live/movie%20hd/seg%200.ts',
        contentType: 'video/MP2T',
        body: const [1, 2, 3, 4],
      );

      final loopback = await proxy.register(
        upstreamUrl: '${upstream.origin}/live/movie%20hd/index.m3u8',
        headers: const {'User-Agent': 'test'},
      );

      // register() hands the player an encoded URL — never a raw space.
      expect(loopback, isNot(contains(' ')));
      expect(loopback, contains('/live/movie%20hd/index.m3u8'));

      final body = await _httpGetString(loopback);
      final loopbackUri = Uri.parse(loopback);
      final sid = loopbackUri.pathSegments[1];
      // The rewritten segment line is encoded, not left with a raw space.
      expect(body, contains('/hls/$sid/live/movie%20hd/seg%200.ts'));
      expect(body, isNot(contains('seg 0.ts')));

      // …and the encoded segment URL still round-trips to the decoded upstream.
      final base = 'http://127.0.0.1:${loopbackUri.port}';
      final segBytes = await _httpGetBytes(
        '$base/hls/$sid/live/movie%20hd/seg%200.ts',
      );
      expect(segBytes, equals(const [1, 2, 3, 4]));
    });

    test('returns 410 for unknown session id', () async {
      await proxy.register(
        upstreamUrl: '${upstream.origin}/cdn/manifest/video/x.m3u8?sec=tok',
        headers: const {'User-Agent': 'test'},
      );
      final port = proxy.debugPort;
      final res = await _httpGetStatus(
        'http://127.0.0.1:$port/hls/deadbeef/cdn/manifest/video/x.m3u8',
      );
      expect(res, 410);
    });

    test('returns upstream status code on 4xx', () async {
      upstream.respondStatus(path: '/cdn/manifest/video/x.m3u8', status: 403);

      final loopback = await proxy.register(
        upstreamUrl: '${upstream.origin}/cdn/manifest/video/x.m3u8',
        headers: const {'User-Agent': 'test'},
      );
      final status = await _httpGetStatus(loopback);
      expect(status, 403);
    });

    test('a DASH manifest comes back with one video rendition and proxied '
        'addresses', () async {
      upstream.respond(
        path: '/v/stream.mpd',
        contentType: 'application/dash+xml',
        body: _mpd('https://other.cdn.test/seg/'),
      );
      final loopback = await proxy.register(
        upstreamUrl: '${upstream.origin}/v/stream.mpd',
        headers: {'User-Agent': 'x'},
        dashRepresentation: 'v720',
      );
      final body = await _httpGetString(loopback);
      expect(body, contains('id="v720"'));
      expect(body, isNot(contains('id="v1080"')));
      expect(body, isNot(contains('id="v480"')));
      // Audio is left alone.
      expect(body, contains('id="a1"'));
      // An absolute BaseURL points back at the proxy, so segments carry the
      // stream's headers.
      expect(body, isNot(contains('https://other.cdn.test')));
      expect(body, contains('/hls/'));
    });
  });
}

class _MockUpstream {
  _MockUpstream._(this._server);

  final HttpServer _server;
  final Map<String, _MockResponse> _routes = {};
  final List<_MockMatcher> _matchers = [];
  Map<String, String>? lastHeaders;
  Uri? lastUri;

  String get origin => 'http://${_server.address.host}:${_server.port}';

  static Future<_MockUpstream> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final mock = _MockUpstream._(server);
    server.listen(mock._handle);
    return mock;
  }

  void respond({
    required String path,
    required String body,
    String? contentType,
  }) {
    _routes[path] = _MockResponse(
      status: 200,
      bytes: utf8.encode(body),
      contentType: contentType,
    );
  }

  void respondBytes({
    required String path,
    required List<int> body,
    int status = 200,
    String? contentType,
    Map<String, String> headers = const {},
  }) {
    _routes[path] = _MockResponse(
      status: status,
      bytes: body,
      contentType: contentType,
      headers: headers,
    );
  }

  void respondStatus({required String path, required int status}) {
    _routes[path] = _MockResponse(status: status, bytes: const []);
  }

  void respondWhere({
    required bool Function(Uri uri) matches,
    required String body,
    String? contentType,
  }) {
    _matchers.add(
      _MockMatcher(
        matches: matches,
        response: _MockResponse(
          status: 200,
          bytes: utf8.encode(body),
          contentType: contentType,
        ),
      ),
    );
  }

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest req) async {
    lastHeaders = {};
    lastUri = req.uri;
    req.headers.forEach((name, values) {
      lastHeaders![name.toLowerCase()] = values.join(',');
    });
    var route = _routes[req.uri.path];
    if (route == null) {
      for (final matcher in _matchers) {
        if (matcher.matches(req.uri)) {
          route = matcher.response;
          break;
        }
      }
    }
    if (route == null) {
      req.response.statusCode = 404;
      await req.response.close();
      return;
    }
    req.response.statusCode = route.status;
    if (route.contentType != null) {
      req.response.headers.set(
        HttpHeaders.contentTypeHeader,
        route.contentType!,
      );
    }
    route.headers.forEach(req.response.headers.set);
    req.response.add(route.bytes);
    await req.response.close();
  }
}

class _MockResponse {
  _MockResponse({
    required this.status,
    required this.bytes,
    this.contentType,
    this.headers = const {},
  });

  final int status;
  final List<int> bytes;
  final String? contentType;
  final Map<String, String> headers;
}

class _MockMatcher {
  _MockMatcher({required this.matches, required this.response});

  final bool Function(Uri uri) matches;
  final _MockResponse response;
}

Future<String> _httpGetString(String url) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(Uri.parse(url));
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    return body;
  } finally {
    client.close();
  }
}

Future<List<int>> _httpGetBytes(String url) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(Uri.parse(url));
    final res = await req.close();
    final out = <int>[];
    await for (final chunk in res) {
      out.addAll(chunk);
    }
    return out;
  } finally {
    client.close();
  }
}

Future<_HttpBytesResponse> _httpGetBytesWithHeaders(
  String url, {
  Map<String, String> headers = const {},
}) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(Uri.parse(url));
    headers.forEach(req.headers.set);
    final res = await req.close();
    final out = <int>[];
    await for (final chunk in res) {
      out.addAll(chunk);
    }
    final responseHeaders = <String, String>{};
    res.headers.forEach((name, values) {
      responseHeaders[name.toLowerCase()] = values.join(',');
    });
    return _HttpBytesResponse(
      statusCode: res.statusCode,
      headers: responseHeaders,
      bytes: out,
    );
  } finally {
    client.close();
  }
}

class _HttpBytesResponse {
  const _HttpBytesResponse({
    required this.statusCode,
    required this.headers,
    required this.bytes,
  });

  final int statusCode;
  final Map<String, String> headers;
  final List<int> bytes;
}

Future<int> _httpGetStatus(String url) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(Uri.parse(url));
    final res = await req.close();
    await res.drain<void>();
    return res.statusCode;
  } finally {
    client.close();
  }
}

List<int> _rc4Bytes(String key, List<int> input) {
  final keyBytes = utf8.encode(key);
  final state = List<int>.generate(256, (i) => i);
  var j = 0;
  for (var i = 0; i < 256; i++) {
    j = (j + state[i] + keyBytes[i % keyBytes.length]) & 0xff;
    final tmp = state[i];
    state[i] = state[j];
    state[j] = tmp;
  }

  final out = List<int>.filled(input.length, 0);
  var i = 0;
  j = 0;
  for (var n = 0; n < input.length; n++) {
    i = (i + 1) & 0xff;
    j = (j + state[i]) & 0xff;
    final tmp = state[i];
    state[i] = state[j];
    state[j] = tmp;
    final k = state[(state[i] + state[j]) & 0xff];
    out[n] = input[n] ^ k;
  }
  return out;
}

String _mpd(String base) =>
    '''<?xml version="1.0"?>
<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" type="static">
  <Period>
    <BaseURL>$base</BaseURL>
    <AdaptationSet mimeType="video/mp4">
      <Representation id="v1080" width="1920" height="1080" bandwidth="5000000"/>
      <Representation id="v720" width="1280" height="720" bandwidth="2500000"/>
      <Representation id="v480" width="854" height="480" bandwidth="1000000"/>
    </AdaptationSet>
    <AdaptationSet mimeType="audio/mp4">
      <Representation id="a1" bandwidth="128000"/>
    </AdaptationSet>
  </Period>
</MPD>''';

/// The smallest PNG shape the unwrapping looks at: signature, then IEND and its CRC.
const _tinyPng = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];
