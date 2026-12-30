import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:soplay/core/js/js_value.dart';
import 'package:soplay/core/network/user_agent.dart';
import 'package:soplay/features/archive/domain/archive_files.dart';
import 'package:soplay/features/archive/domain/archive_item.dart';

enum ArchiveErrorKind { unreachable, timeout, busy, server, notFound }

class ArchiveException implements Exception {
  const ArchiveException(this.kind, {this.status});

  final ArchiveErrorKind kind;
  final int? status;

  /// Whether asking for something else right now would fail the same way.
  bool get isOutage =>
      kind != ArchiveErrorKind.notFound && kind != ArchiveErrorKind.server;

  @override
  String toString() => status == null
      ? 'archive: ${kind.name}'
      : 'archive: ${kind.name} $status';
}

typedef ArchivePage = ({List<ArchiveItem> items, int total});
typedef ArchiveRecord = ({ArchiveItem item, List<ArchiveFile> files});

/// The Internet Archive's public search and metadata, read without a key. Its
/// own [Dio]: the app's one carries Sozo headers and logging.
class ArchiveClient {
  ArchiveClient({Dio? dio, DateTime Function()? now})
    : _dio = dio ?? Dio(),
      _now = now ?? DateTime.now;

  static const Duration timeout = Duration(seconds: 20);
  static const Duration _keepSearch = Duration(hours: 6);
  static const Duration _keepRecord = Duration(hours: 1);
  static const Duration _restAfterRefusal = Duration(seconds: 30);
  static const int _kept = 120;
  static const int _maxBytes = 24 * 1024 * 1024;

  static const List<String> _fields = [
    'identifier',
    'title',
    'year',
    'date',
    'subject',
    'licenseurl',
    'publicdate',
  ];

  final Dio _dio;
  final DateTime Function() _now;
  final Map<String, ({DateTime until, Future<Object> value})> _memo = {};
  DateTime? _restUntil;

  Future<ArchivePage> search(String query, {int page = 1, int rows = 40}) {
    final url = Uri.https('archive.org', '/advancedsearch.php', {
      'q': query,
      'fl[]': _fields,
      'sort[]': 'downloads desc',
      'rows': '$rows',
      'page': '$page',
      'output': 'json',
    });
    return _shared('$url', _keepSearch, () async {
      final response = jsonMap((await _get(url))?['response']);
      // A query it cannot read is answered with 200 and an `error` line.
      if (response == null) {
        throw const ArchiveException(ArchiveErrorKind.server);
      }
      return (
        items: [for (final d in jsonMaps(response['docs'])) ArchiveItem(d)],
        total: jsonInt(response['numFound']) ?? 0,
      );
    });
  }

  Future<ArchiveRecord> item(String identifier) =>
      _shared(identifier, _keepRecord, () async {
        final json = await _get(
          Uri.https('archive.org', '/metadata/$identifier'),
        );
        final metadata = jsonMap(json?['metadata']);
        // An address nobody uses, and one taken down, both answer with 200.
        if (json == null || metadata == null || json['is_dark'] == true) {
          throw const ArchiveException(ArchiveErrorKind.notFound);
        }
        return (
          item: ArchiveItem(metadata),
          files: ArchiveFiles.parse(json['files']),
        );
      });

  /// One request between everybody asking for the same thing. A failure is not
  /// kept.
  Future<T> _shared<T extends Object>(
    String key,
    Duration keep,
    Future<T> Function() ask,
  ) async {
    final hit = _memo.remove(key);
    if (hit != null && _now().isBefore(hit.until)) {
      _memo[key] = hit;
      return await hit.value as T;
    }
    final value = ask();
    _memo[key] = (until: _now().add(keep), value: value);
    while (_memo.length > _kept) {
      _memo.remove(_memo.keys.first);
    }
    try {
      return await value;
    } catch (_) {
      if (identical(_memo[key]?.value, value)) _memo.remove(key);
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> _get(Uri url) async {
    final rest = _restUntil;
    if (rest != null && _now().isBefore(rest)) {
      throw const ArchiveException(ArchiveErrorKind.busy);
    }
    final cancel = CancelToken();
    try {
      return await _fetch(url, cancel).timeout(timeout);
    } on TimeoutException {
      cancel.cancel();
      throw const ArchiveException(ArchiveErrorKind.timeout);
    } on ArchiveException {
      rethrow;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 429 || status == 503) {
        _restUntil = _now().add(_restAfterRefusal);
      }
      throw ArchiveException(switch (e.type) {
        DioExceptionType.badResponse when status == 404 =>
          ArchiveErrorKind.notFound,
        DioExceptionType.badResponse when status == 429 || status == 503 =>
          ArchiveErrorKind.busy,
        DioExceptionType.badResponse => ArchiveErrorKind.server,
        DioExceptionType.connectionTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.sendTimeout => ArchiveErrorKind.timeout,
        _ => ArchiveErrorKind.unreachable,
      }, status: status);
    } on FormatException {
      throw const ArchiveException(ArchiveErrorKind.server);
    } catch (_) {
      throw const ArchiveException(ArchiveErrorKind.unreachable);
    }
  }

  Future<Map<String, dynamic>?> _fetch(Uri url, CancelToken cancel) async {
    final response = await _dio.getUri<ResponseBody>(
      url,
      cancelToken: cancel,
      options: Options(
        responseType: ResponseType.stream,
        headers: {
          'User-Agent': kSozoUserAgent,
          'Accept': 'application/json, */*;q=0.5',
        },
      ),
    );
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.data!.stream) {
      bytes.add(chunk);
      if (bytes.length > _maxBytes) {
        cancel.cancel();
        throw const ArchiveException(ArchiveErrorKind.server);
      }
    }
    final body = bytes.takeBytes();
    return jsonMap(
      body.length > 300 * 1024 ? await compute(_decode, body) : _decode(body),
    );
  }
}

Object? _decode(Uint8List body) =>
    jsonDecode(utf8.decode(body, allowMalformed: true));
