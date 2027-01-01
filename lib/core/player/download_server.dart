import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:soplay/core/player/hls_segment_filter.dart';

/// Gives a downloaded HLS episode to the iPhone's player over http: AVPlayer
/// does not open a playlist from a file.
///
/// One folder at a time, to this device only, at an address nobody can guess.
class DownloadServer {
  static const Map<String, String> _types = {
    'm3u8': 'application/vnd.apple.mpegurl',
    'ts': 'video/mp2t',
    'mp4': 'video/mp4',
    'm4s': 'video/mp4',
    'm4v': 'video/mp4',
    'cmfv': 'video/mp4',
    'bin': 'application/octet-stream',
  };
  static const int _wrapperLimit = 2 * 1024 * 1024;

  final math.Random _random = math.Random.secure();
  HttpServer? _server;
  Future<HttpServer>? _starting;
  AppLifecycleListener? _life;
  int _port = 0;
  String? _folder;
  String _key = '';

  @visibleForTesting
  HttpServer? get server => _server;

  /// Where the player finds [playlist] until [close]. The folder served before
  /// it is no longer answered for.
  Future<String> open(String playlist) async {
    final folder = await File(playlist).parent.resolveSymbolicLinks();
    final key = List.generate(
      4,
      (_) => _random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0'),
    ).join();
    _folder = folder;
    _key = key;
    _life ??= AppLifecycleListener(onResume: () => unawaited(_revive()));
    final server = await _running();
    final name = Uri.encodeComponent(Uri.file(playlist).pathSegments.last);
    return 'http://127.0.0.1:${server.port}/saved/$key/$name';
  }

  /// Ends what [open] answered with [url]. Nothing happens if another download
  /// is being served by now.
  Future<void> close(String url) async {
    if (_folder == null || !url.contains('/saved/$_key/')) return;
    await dispose();
  }

  Future<void> dispose() async {
    _folder = null;
    _key = '';
    _life?.dispose();
    _life = null;
    await _starting?.then((_) {}, onError: (_) {});
    // Opened again while it was starting.
    if (_folder != null) return;
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> _revive() async {
    if (_server == null) return;
    try {
      await _running();
    } catch (e) {
      debugPrint('[downloads] not served again: $e');
    }
  }

  Future<HttpServer> _running() =>
      _starting ??= _start().whenComplete(() => _starting = null);

  /// iOS takes the listening socket of an app that was suspended, and says
  /// nothing. The same port again, so that a paused episode plays on.
  Future<HttpServer> _start() async {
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
        await known.close(force: true).catchError((_) {});
      }
    }
    HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, _port);
    } on SocketException {
      if (_port == 0) rethrow;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    }
    server.listen((r) => unawaited(_answer(r)), onError: (_) {});
    _port = server.port;
    return _server = server;
  }

  Future<void> _answer(HttpRequest request) async {
    try {
      await _serve(request);
    } catch (_) {
      // The player went away, or the file did.
      try {
        (await request.response.detachSocket(writeHeaders: false)).destroy();
      } catch (_) {}
    }
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    final file = await _fileFor(request);
    if (file == null) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    final (from, type) = await _look(file);
    final total = await file.length() - from;
    response.headers
      ..set(HttpHeaders.contentTypeHeader, type)
      ..set(HttpHeaders.acceptRangesHeader, 'bytes');

    final asked = _range(request.headers.value(HttpHeaders.rangeHeader), total);
    if (asked != null && asked.start > asked.end) {
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
      await response.close();
      return;
    }
    final (:start, :end) = asked ?? (start: 0, end: total - 1);
    if (asked != null) {
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$total',
      );
    }
    response.contentLength = end - start + 1;
    if (request.method != 'HEAD') {
      await response.addStream(file.openRead(from + start, from + end + 1));
    }
    await response.close();
  }

  /// The file asked for, if it is one of the download's own media files: not
  /// its records, which hold the link it came from, and not a way out of the
  /// folder.
  Future<File?> _fileFor(HttpRequest request) async {
    final folder = _folder;
    final path = request.uri.pathSegments;
    if (folder == null ||
        (request.method != 'GET' && request.method != 'HEAD') ||
        path.length != 3 ||
        path[0] != 'saved' ||
        path[1] != _key) {
      return null;
    }
    final name = path[2];
    if (name.contains(RegExp(r'[/\\]')) || !_types.containsKey(_endOf(name))) {
      return null;
    }
    final file = File('$folder/$name');
    final kind = await FileSystemEntity.type(file.path, followLinks: false);
    return kind == FileSystemEntityType.file ? file : null;
  }

  static String _endOf(String name) =>
      name.substring(name.lastIndexOf('.') + 1).toLowerCase();

  /// Where the media in [file] begins, and what it is. Every segment is saved
  /// as `.ts`, fragmented MP4 and the ones that came wrapped in a picture too.
  static Future<(int, String)> _look(File file) async {
    final end = _endOf(file.path);
    final named = _types[end]!;
    if (end != 'ts') return (0, named);
    final reader = await file.open();
    try {
      final head = await reader.read(12);
      if (startsWithPng(head)) {
        await reader.setPosition(0);
        return (
          transportStreamStart(await reader.read(_wrapperLimit)) ?? 0,
          named,
        );
      }
      if (head.length < 8) return (0, named);
      final box = String.fromCharCodes(head, 4, 8);
      if (const {
        'ftyp',
        'styp',
        'sidx',
        'moof',
        'emsg',
        'prft',
      }.contains(box)) {
        return (0, 'video/mp4');
      }
      final adts = head[0] == 0xff && head[1] & 0xf0 == 0xf0;
      if (adts || String.fromCharCodes(head, 0, 3) == 'ID3') {
        return (0, 'audio/aac');
      }
      return (0, named);
    } finally {
      await reader.close();
    }
  }

  static final RegExp _asked = RegExp(r'^bytes=(\d*)-(\d*)$');

  /// Null for the whole file; an empty range for one past its end.
  static ({int start, int end})? _range(String? header, int total) {
    final match = _asked.firstMatch(header?.trim() ?? '');
    if (match == null) return null;
    final from = int.tryParse(match[1]!);
    final to = int.tryParse(match[2]!);
    if (from == null) {
      if (to == null) return null;
      return (start: math.max(0, total - to), end: total - 1);
    }
    if (to != null && to < from) return null;
    return (start: from, end: math.min(to ?? total - 1, total - 1));
  }
}
