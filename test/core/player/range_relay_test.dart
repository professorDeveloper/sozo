import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/player/range_relay.dart';

const _kb = 1024;
const _mb = 1024 * _kb;

int _byteAt(int i) => (i * 31 + (i >> 8)) & 0xff;

void main() {
  late _Archive archive;
  late RangeRelay relay;

  setUp(() async {
    archive = await _Archive.start(40 * _mb);
    relay = RangeRelay(silence: const Duration(seconds: 2));
  });

  tearDown(() async {
    await relay.dispose();
    await archive.close();
  });

  test('a slow server is read over several connections at once', () async {
    // Nobody gets a byte past the first piece before four are asking, so one
    // connection alone never gets there.
    archive.together = 4;
    final url = await relay.register(archive.film);
    final got = await _get(url, range: 'bytes=0-3145727');
    expect(got.status, 206);
    expect(got.isFilmFrom(0, 3 * _mb), isTrue);
  });

  test('the redirect is followed once, not for every request', () async {
    final url = await relay.register(archive.film);
    await _get(url, range: 'bytes=0-1');
    await _get(url, range: 'bytes=0-1048575');
    await _get(url, range: 'bytes=20971520-22020095');
    expect(archive.redirects, 1);
  });

  test('a start that is tried again goes on from what has arrived', () async {
    final first = await relay.register(archive.film);
    await _get(first, range: 'bytes=0-1048575');
    final asked = archive.asked.length;

    final again = await relay.register(archive.film);
    final got = await _get(again, range: 'bytes=0-1048575');
    expect(got.isFilmFrom(0, _mb), isTrue);
    expect(archive.asked.length, asked);
  });

  test('a place the player has left is not read any further', () async {
    final url = await relay.register(archive.film);
    await _peek(url, 'bytes=0-');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    archive.asked.clear();

    final got = await _get(url, range: 'bytes=31457280-33554431');
    expect(got.isFilmFrom(30 * _mb, 2 * _mb), isTrue);
    expect(archive.asked, isNotEmpty);
    expect(archive.asked.where((from) => from < 30 * _mb), isEmpty);
  });

  test('a connection that breaks goes on from the same byte', () async {
    final url = await relay.register(archive.film);
    await _get(url, range: 'bytes=0-1');
    archive.cutAt = 100 * _kb;
    final got = await _get(url, range: 'bytes=1048576-1310719');
    expect(got.isFilmFrom(_mb, 256 * _kb), isTrue);
    expect(archive.asked, contains(_mb + 100 * _kb));
  });

  test('a connection that hardly moves gives way to another', () async {
    final url = await relay.register(archive.film);
    await _get(url, range: 'bytes=0-1048575');
    archive.stuckAt = 2 * _mb;
    final clock = Stopwatch()..start();
    final got = await _get(url, range: 'bytes=2097152-2359295');
    expect(got.isFilmFrom(2 * _mb, 256 * _kb), isTrue);
    expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('a film that moved to another server is found again', () async {
    final url = await relay.register(archive.film);
    await _get(url, range: 'bytes=0-1');
    archive.node = 'second';
    final got = await _get(url, range: 'bytes=5242880-5505023');
    expect(got.isFilmFrom(5 * _mb, 256 * _kb), isTrue);
    expect(archive.redirects, greaterThan(1));
  });

  test('a server that has gone is told to the player', () async {
    final url = await relay.register(archive.film);
    await _get(url, range: 'bytes=0-1');
    archive.gone = true;
    // The last piece: nothing else is being read beside it.
    final last = _get(url, range: 'bytes=${40 * _mb - 10}-');
    await expectLater(
      last.timeout(const Duration(seconds: 10)),
      throwsA(isA<HttpException>()),
    );
  });

  test('a server without ranges is left to the player itself', () async {
    archive.ranges = false;
    final url = await relay.register(archive.film);
    final got = await _get(url, range: 'bytes=0-1');
    expect(got.status, 307);
    expect(got.header('location'), archive.film);
  });

  test('answers as a file server does', () async {
    final url = await relay.register(archive.film);
    const total = 40 * _mb;

    final probe = await _get(url, range: 'bytes=0-1');
    expect(probe.header('content-range'), 'bytes 0-1/$total');
    expect(probe.header('content-type'), 'video/mp4');
    expect(probe.header('accept-ranges'), 'bytes');
    expect(probe.isFilmFrom(0, 2), isTrue);

    final tail = await _get(url, range: 'bytes=-1000');
    expect(tail.isFilmFrom(total - 1000, 1000), isTrue);

    final head = await _get(url, method: 'HEAD');
    expect(head.status, 200);
    expect(head.header('content-length'), '$total');
    expect(head.bytes, isEmpty);

    final past = await _get(url, range: 'bytes=$total-');
    expect(past.status, 416);
    expect(past.header('content-range'), 'bytes */$total');
  });

  test('a file smaller than a piece comes whole', () async {
    archive.length = 1000;
    final got = await _get(await relay.register(archive.film));
    expect(got.status, 200);
    expect(got.isFilmFrom(0, 1000), isTrue);
  });

  test('the next film takes the place of the one before', () async {
    final first = await relay.register(archive.film);
    final second = await relay.register('${archive.film}?2');
    expect((await _get(first, range: 'bytes=0-1')).status, 404);
    expect((await _get(second, range: 'bytes=0-1')).status, 206);
  });
}

class _Got {
  _Got(this.status, this.headers, this.bytes);

  final int status;
  final HttpHeaders headers;
  final Uint8List bytes;

  String? header(String name) => headers.value(name);

  bool isFilmFrom(int start, int length) {
    if (bytes.length != length) return false;
    for (var i = 0; i < length; i++) {
      if (bytes[i] != _byteAt(start + i)) return false;
    }
    return true;
  }
}

Future<_Got> _get(String url, {String? range, String method = 'GET'}) async {
  final client = HttpClient();
  try {
    final request = await client.openUrl(method, Uri.parse(url));
    request.followRedirects = false;
    if (range != null) request.headers.set('range', range);
    final response = await request.close();
    final bytes = BytesBuilder(copy: false);
    await response.forEach(bytes.add);
    return _Got(response.statusCode, response.headers, bytes.takeBytes());
  } finally {
    client.close(force: true);
  }
}

/// Opens a range, takes the first bytes and hangs up, as AVPlayer does when it
/// looks for the index.
Future<void> _peek(String url, String range) async {
  final client = HttpClient();
  final request = await client.getUrl(Uri.parse(url));
  request.headers.set('range', range);
  final response = await request.close();
  final first = Completer<void>();
  final reading = response.listen((_) {
    if (!first.isCompleted) first.complete();
  }, onError: (_) {});
  await first.future;
  await reading.cancel();
  client.close(force: true);
}

/// `/download/…` redirects to a node, which answers in ranges.
class _Archive {
  _Archive._(this._server, this.length);

  static Future<_Archive> start(int length) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final archive = _Archive._(server, length);
    server.listen((r) => archive._answer(r).catchError((_) {}));
    return archive;
  }

  final HttpServer _server;
  int length;
  String node = 'first';
  bool ranges = true;
  bool gone = false;

  /// How many have to be asking before anyone past the first piece is answered.
  int together = 1;

  /// Breaks the next connection after so many bytes.
  int? cutAt;

  /// The next request from this byte gets one byte and then nothing.
  int? stuckAt;

  int redirects = 0;
  final List<int> asked = [];
  final List<Completer<void>> _waiting = [];

  String get film => 'http://127.0.0.1:${_server.port}/download/x/film.mp4';

  Future<void> close() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final response = request.response..bufferOutput = false;
    final path = request.uri.pathSegments;
    if (gone) {
      response.statusCode = 404;
      return response.close();
    }
    if (path.first == 'download') {
      redirects++;
      return response.redirect(Uri.parse('/$node/film.mp4'));
    }
    if (path.first != node) {
      response.statusCode = 404;
      return response.close();
    }
    response.headers.contentType = ContentType('video', 'mp4');
    final range = RegExp(
      r'bytes=(\d+)-(\d+)',
    ).firstMatch(request.headers.value('range') ?? '');
    if (!ranges || range == null) {
      response.add(Uint8List(10));
      return response.close();
    }
    final from = int.parse(range[1]!);
    var to = int.parse(range[2]!);
    if (to >= length) to = length - 1;
    asked.add(from);
    if (from > 0 && together > 1) {
      final turn = Completer<void>();
      _waiting.add(turn);
      if (_waiting.length >= together) {
        together = 1;
        for (final w in _waiting) {
          w.complete();
        }
      }
      await turn.future;
    }
    response
      ..statusCode = 206
      ..contentLength = to - from + 1
      ..headers.set('content-range', 'bytes $from-$to/$length');
    final body = Uint8List.fromList([
      for (var i = from; i <= to; i++) _byteAt(i),
    ]);
    if (stuckAt == from) {
      stuckAt = null;
      response.add(body.sublist(0, 1));
      await response.flush();
      await Future<void>.delayed(const Duration(seconds: 20));
      return;
    }
    final cut = cutAt;
    if (cut != null) {
      cutAt = null;
      final socket = await response.detachSocket();
      socket.add(body.sublist(0, cut));
      await socket.flush();
      return socket.destroy();
    }
    response.add(body);
    return response.close();
  }
}
