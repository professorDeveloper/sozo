import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// Reads one large file over several connections for a player that uses one.
///
/// The Internet Archive gives a connection from far away 50 to 170 KB/s, which
/// is about what its films play at, and before the first frame a player has to
/// read an index of some 3 MB. Each further connection gets as much again. So
/// the player reads from this device, and the file comes here in pieces.
///
/// Pieces are kept for a while: a player asks for the same bytes more than
/// once as it opens a file, and a start that is tried again goes on from what
/// has arrived. A file that cannot be read in ranges is given back to the
/// player with a redirect to its own address.
class RangeRelay {
  RangeRelay({
    this.connections = 6,
    this.silence = const Duration(seconds: 25),
    HttpClient Function()? client,
  }) : _newClient = client ?? HttpClient.new;

  /// As many as a browser opens to one host.
  final int connections;

  /// How long nothing at all may arrive before the player is told.
  final Duration silence;

  final HttpClient Function() _newClient;
  final math.Random _random = math.Random.secure();
  HttpServer? _server;
  _RelayedFile? _file;

  /// Where on this device the player finds [url]. One file at a time: another
  /// one takes its place.
  Future<String> register(
    String url, {
    Map<String, String> headers = const {},
  }) async {
    final server = await _running();
    final address = Uri.parse(url);
    var file = _file;
    if (file == null || file.url != address) {
      file?.close();
      file = _file = _RelayedFile(
        id: List.generate(
          4,
          (_) => _random.nextInt(1 << 32).toRadixString(16),
        ).join(),
        url: address,
        headers: headers,
        connections: connections,
        silence: silence,
        client: _newClient(),
      );
    }
    final name = address.pathSegments.lastOrNull ?? '';
    return 'http://127.0.0.1:${server.port}/file/${file.id}/'
        '${Uri.encodeComponent(name)}';
  }

  Future<void> dispose() async {
    _file?.close();
    _file = null;
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  /// iOS takes the listening socket of an app that was suspended, and says
  /// nothing.
  Future<HttpServer> _running() async {
    final known = _server;
    if (known != null) {
      try {
        final socket = await Socket.connect(
          known.address,
          known.port,
          timeout: const Duration(seconds: 1),
        );
        socket.destroy();
        return known;
      } catch (_) {
        unawaited(known.close(force: true).catchError((_) {}));
      }
    }
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) => unawaited(_handle(r)), onError: (_) {});
    return _server = server;
  }

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.pathSegments;
    final file = _file;
    try {
      if (file == null || path.length < 2 || path[1] != file.id) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      await file.serve(request);
    } catch (_) {
      // The player went away, or the file did.
    }
  }
}

/// A server that is not serving this file in ranges.
class _Refused implements Exception {
  const _Refused(this.status);

  final int status;
}

class _RelayedFile {
  _RelayedFile({
    required this.id,
    required this.url,
    required this.headers,
    required int connections,
    required this.silence,
    required this.client,
  }) : _connections = connections {
    client
      ..autoUncompress = false
      ..userAgent = null;
  }

  static const int _size = 256 * 1024;

  /// Pieces fetched past the one being read, and pieces held in all.
  static const int _ahead = 24;
  static const int _held = 64;
  static const Duration _idle = Duration(minutes: 2);

  final String id;
  final Uri url;
  final Map<String, String> headers;
  final Duration silence;
  final HttpClient client;

  /// The one read longest ago comes first.
  final Map<int, _Piece> _pieces = {};
  final Map<int, _Fetch> _fetches = {};
  final List<_Reader> _readers = [];
  int _connections;

  /// Where the redirect led. Asked for again as soon as it fails.
  Uri? _node;
  int? _total;
  ContentType? _type;

  /// How long a piece takes, lately.
  Duration? _usual;
  Completer<Object?>? _opened;

  /// Since when the server owes something, or when it last sent any of it.
  /// Null while nothing is asked for.
  DateTime? _heard;
  Timer? _rest;
  bool _closed = false;

  void close() {
    _closed = true;
    _rest?.cancel();
    _fail();
    _forget();
    client.close(force: true);
  }

  void _forget() {
    for (final f in _fetches.values.toList()) {
      f.drop();
    }
    _fetches.clear();
    _pieces.clear();
  }

  void _fail() {
    for (final p in _pieces.values) {
      p.wake(failed: true);
    }
  }

  // --- the player's side ---------------------------------------------------

  static final RegExp _range = RegExp(r'^bytes=(\d*)-(\d*)$');

  Future<void> serve(HttpRequest request) async {
    final response = request.response;
    final error = await _open();
    if (error is _Refused) {
      await response.redirect(url, status: HttpStatus.temporaryRedirect);
      return;
    }
    if (error != null) {
      (await response.detachSocket(writeHeaders: false)).destroy();
      return;
    }
    final total = _total!;
    var start = 0;
    var end = total - 1;
    final asked = _range.firstMatch(
      request.headers.value(HttpHeaders.rangeHeader) ?? '',
    );
    if (asked != null) {
      final from = int.tryParse(asked[1]!);
      final to = int.tryParse(asked[2]!);
      if (from != null) {
        start = from;
        if (to != null) end = math.min(to, end);
      } else if (to != null) {
        start = math.max(0, total - to);
      }
    }
    response.headers
      ..contentType = _type
      ..set(HttpHeaders.acceptRangesHeader, 'bytes');
    if (start > end) {
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
      await response.close();
      return;
    }
    if (asked != null) {
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$total',
      );
    }
    response.contentLength = end - start + 1;
    if (request.method == 'HEAD') {
      await response.close();
      return;
    }
    await _send(response, _Reader(start, end));
  }

  /// On the bare socket: [HttpResponse] goes on taking bytes for a player that
  /// has hung up, and each place it looked into would be read to the end.
  Future<void> _send(HttpResponse response, _Reader reader) async {
    response.persistentConnection = false;
    final socket = await response.detachSocket();
    final left = Completer<bool>();
    void leave([Object? _]) {
      if (!left.isCompleted) left.complete(false);
      _readers.remove(reader);
    }

    socket.listen((_) {}, onDone: leave, onError: leave);
    _rest?.cancel();
    _readers.add(reader);
    try {
      while (reader.at <= reader.end && !left.isCompleted) {
        final index = reader.at ~/ _size;
        final piece = _pieces.remove(index) ?? _Piece(_lengthOf(index));
        _pieces[index] = piece;
        _fill();
        final from = reader.at - index * _size;
        if (piece.have <= from) {
          final goesOn = await Future.any([
            piece.more,
            left.future,
          ]).timeout(const Duration(seconds: 1), onTimeout: () => true);
          if (goesOn) continue;
          break;
        }
        final to = math.min(piece.have, reader.end + 1 - index * _size);
        socket.add(Uint8List.sublistView(piece.bytes, from, to));
        await socket.flush();
        reader.at += to - from;
      }
      // Short of what was promised, the player sees a broken connection.
      await socket.close();
    } finally {
      leave();
      socket.destroy();
      if (_readers.isEmpty && !_closed) {
        _rest?.cancel();
        _rest = Timer(_idle, _forget);
      }
      _fill();
    }
  }

  // --- the server's side ---------------------------------------------------

  int _lengthOf(int index) {
    final total = _total;
    return total == null ? _size : math.min(_size, total - index * _size);
  }

  bool _has(int index) => (_pieces[index]?.have ?? 0) >= _lengthOf(index);

  /// Null, or why the file cannot be read.
  Future<Object?> _open() {
    final known = _opened;
    if (known != null) return known.future;
    final opened = _opened = Completer<Object?>();
    Future<void> start() async {
      Object? error;
      for (var tries = 0; tries < 3; tries++) {
        error = await _fetch(0);
        if (opened.isCompleted) return;
        if (error is _Refused) break;
      }
      _opened = null;
      opened.complete(error ?? const HttpException('closed'));
    }

    unawaited(start());
    return opened.future;
  }

  /// Starts what is needed next: the piece each reader waits for, then the
  /// ones ahead of the latest reader, then the ones ahead of the others.
  void _fill() {
    if (_total == null || _closed) return;
    final wanted = <int>{};
    void want(_Reader r, int depth) {
      final i = r.at ~/ _size + depth;
      if (i * _size <= r.end && !_has(i)) wanted.add(i);
    }

    for (final r in _readers.reversed) {
      want(r, 0);
    }
    final now = {...wanted};
    for (final r in _readers.reversed) {
      for (var depth = 1; depth < _ahead; depth++) {
        want(r, depth);
      }
    }
    _heard = wanted.isEmpty ? null : _heard ?? DateTime.now();
    for (final i in wanted) {
      if (_fetches.containsKey(i)) continue;
      if (_fetches.length >= _connections) {
        // Only for the bytes somebody is waiting for. A player looks into
        // several places as it opens a file, and everything it leaves behind
        // there would be cut off for nothing.
        if (!now.contains(i)) break;
        final spare =
            _fetches.keys.where((f) => !wanted.contains(f)).firstOrNull ??
            wanted.lastWhere(
              (w) => _fetches.containsKey(w) && !now.contains(w),
              orElse: () => -1,
            );
        if (spare < 0) break;
        _fetches.remove(spare)!.drop();
      }
      unawaited(_fetch(i));
    }
    // One connection can be forty times slower than the next. With nothing
    // else left to ask for, what it holds up goes to another.
    for (final i in now) {
      if (_fetches.length >= _connections) break;
      if (!_isLate(i)) continue;
      _fetches.remove(i)!.drop();
      unawaited(_fetch(i));
    }
    bool isNear(int i, _Reader r) {
      final past = i - r.at ~/ _size;
      return past >= 0 && past < _ahead;
    }

    for (final i in _pieces.keys.toList()) {
      if (_pieces.length <= _held) break;
      if (!_fetches.containsKey(i) && !_readers.any((r) => isNear(i, r))) {
        _pieces.remove(i);
      }
    }
  }

  bool _isLate(int index) {
    final fetch = _fetches[index];
    final usual = _usual;
    if (fetch == null || usual == null) return false;
    final allowed = math.max(1200, usual.inMilliseconds * 3);
    return fetch.age.elapsedMilliseconds > allowed * _pieces[index]!.tries;
  }

  /// Null, or what went wrong.
  Future<Object?> _fetch(int index) async {
    final fetch = _fetches[index] = _Fetch();
    final piece = _pieces.putIfAbsent(index, () => _Piece(_lengthOf(index)));
    final whole = piece.have == 0;
    Object? error;
    try {
      await _read(fetch, piece, index);
      if (whole && !fetch.dropped) {
        _usual = ((_usual ?? fetch.age.elapsed) * 3 + fetch.age.elapsed) ~/ 4;
      }
    } catch (e) {
      error = e;
      if (!fetch.dropped) await _afterFailure(e);
    }
    if (identical(_fetches[index], fetch)) _fetches.remove(index);
    _fill();
    return error;
  }

  Future<void> _afterFailure(Object error) async {
    _node = null;
    if (_total == null) return;
    if (error is _Refused &&
        (error.status == HttpStatus.tooManyRequests ||
            error.status == HttpStatus.serviceUnavailable)) {
      _connections = math.max(1, math.min(_connections, _fetches.length ~/ 2));
    }
    final heard = _heard;
    if (heard != null && DateTime.now().difference(heard) >= silence) {
      _heard = null;
      _fail();
    }
    if (error is TimeoutException) return;
    await Future<void>.delayed(const Duration(seconds: 1));
  }

  Future<void> _read(_Fetch fetch, _Piece piece, int index) async {
    final asked = _node ?? url;
    // Now and then a connection goes quiet, with the player waiting for just
    // that piece. A new one costs less than hoping.
    final patience = Duration(seconds: piece.tries++ == 0 ? 6 : 12);
    final opening = client.getUrl(asked);
    final request = fetch.request = await opening.timeout(
      patience,
      onTimeout: () {
        opening.then((r) => r.abort(), onError: (_) {});
        throw TimeoutException('no connection', patience);
      },
    );
    if (fetch.dropped) {
      request.abort();
      return;
    }
    headers.forEach(request.headers.set);
    final from = index * _size + piece.have;
    request.headers.set(
      HttpHeaders.rangeHeader,
      'bytes=$from-${(index + 1) * _size - 1}',
    );
    final response = await request.close().timeout(
      patience,
      onTimeout: () {
        request.abort();
        throw TimeoutException('no answer', patience);
      },
    );
    final body = fetch.body = StreamIterator(response.timeout(patience));
    try {
      final total = int.tryParse(
        response.headers
                .value(HttpHeaders.contentRangeHeader)
                ?.split('/')
                .last ??
            '',
      );
      if (response.statusCode != HttpStatus.partialContent ||
          total == null ||
          total != (_total ?? total)) {
        throw _Refused(response.statusCode);
      }
      _node = response.redirects.fold<Uri>(
        asked,
        (at, r) => at.resolveUri(r.location),
      );
      if (_total == null) {
        _total = total;
        _type = response.headers.contentType;
      }
      if (_opened case final o? when !o.isCompleted) o.complete(null);
      while (await body.moveNext()) {
        if (fetch.dropped) return;
        _heard = DateTime.now();
        piece.add(body.current);
      }
      if (!fetch.dropped && !_has(index)) {
        throw const HttpException('cut short');
      }
    } finally {
      unawaited(body.cancel());
    }
  }
}

class _Reader {
  _Reader(this.at, this.end);

  int at;
  final int end;
}

class _Fetch {
  final Stopwatch age = Stopwatch()..start();
  HttpClientRequest? request;
  StreamIterator<List<int>>? body;
  bool dropped = false;

  void drop() {
    dropped = true;
    final open = body;
    if (open == null) {
      request?.abort();
    } else {
      unawaited(open.cancel());
    }
  }
}

class _Piece {
  _Piece(int length) : bytes = Uint8List(length);

  final Uint8List bytes;
  int have = 0;
  int tries = 0;
  Completer<bool>? _more;

  /// Completes with the next bytes, or with false when there will be none.
  Future<bool> get more => (_more ??= Completer<bool>()).future;

  void add(List<int> chunk) {
    bytes.setRange(have, have + chunk.length, chunk);
    have += chunk.length;
    wake();
  }

  void wake({bool failed = false}) {
    _more?.complete(!failed);
    _more = null;
  }
}
