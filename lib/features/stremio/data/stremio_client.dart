import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:soplay/core/js/js_value.dart';
import 'package:soplay/core/network/user_agent.dart';
import 'package:soplay/features/stremio/domain/stremio_addon.dart';
import 'package:soplay/features/stremio/domain/stremio_error.dart';
import 'package:soplay/features/stremio/domain/stremio_manifest.dart';
import 'package:soplay/features/stremio/domain/stremio_urls.dart';

typedef StremioCatalogPage = ({
  List<Map<String, dynamic>> metas,

  /// What the addon says about a next page, when it says anything.
  bool? hasMore,
});

/// The Stremio addon protocol over http. Its own [Dio]: the app's one carries
/// Sozo headers and logging, and neither belongs in a request to an addon.
class StremioClient {
  StremioClient({Dio? dio, DateTime Function()? now})
    : _dio = dio ?? Dio(),
      _now = now ?? DateTime.now;

  final Dio _dio;
  final DateTime Function() _now;

  static const Duration catalogTimeout = Duration(seconds: 10);
  static const Duration metaTimeout = Duration(seconds: 12);

  /// Stream addons ask many sites at once and are the slow ones.
  static const Duration streamTimeout = Duration(seconds: 20);
  static const Duration subtitleTimeout = Duration(seconds: 8);
  static const Duration manifestTimeout = Duration(seconds: 15);

  static const int _maxBytes = 16 * 1024 * 1024;

  final Map<String, ({DateTime until, Future<Object?> value})> _cache = {};

  Future<StremioManifest> manifest(String manifestUrl) async {
    final Object? json;
    try {
      json = await _get(Uri.parse(manifestUrl), manifestTimeout);
    } on StremioException catch (e) {
      // A page that is not there, or not JSON, is a wrong address here.
      if (e.kind == StremioErrorKind.notFound) {
        throw const StremioException(StremioErrorKind.notAddon);
      }
      rethrow;
    }
    return StremioManifest.parse(json);
  }

  Future<StremioCatalogPage> catalog(
    StremioAddon addon,
    StremioCatalog catalog, {
    String? search,
    String? genre,
    int skip = 0,
  }) async {
    final json = await _cached(
      StremioUrls.resource(
        addon.manifestUrl,
        'catalog',
        catalog.type,
        catalog.id,
        {
          'search': ?search,
          'genre': ?genre ?? catalog.defaultGenre,
          if (skip > 0) 'skip': '$skip',
        },
      ),
      timeout: catalogTimeout,
      keep: const Duration(minutes: 5),
    );
    return (
      metas: jsonMaps(json['metas']),
      hasMore: json['hasMore'] is bool ? json['hasMore'] as bool : null,
    );
  }

  /// Null when the addon has no page for this id.
  Future<Map<String, dynamic>?> meta(
    StremioAddon addon,
    String type,
    String id,
  ) async {
    try {
      final json = await _cached(
        StremioUrls.resource(addon.manifestUrl, 'meta', type, id),
        timeout: metaTimeout,
        keep: const Duration(minutes: 10),
      );
      final meta = jsonMap(json['meta']);
      return meta == null || jsonText(meta['name']) == null ? null : meta;
    } on StremioException catch (e) {
      if (e.kind == StremioErrorKind.notFound) return null;
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> streams(
    StremioAddon addon,
    String type,
    String id,
  ) => _list(
    StremioUrls.resource(addon.manifestUrl, 'stream', type, id),
    'streams',
    timeout: streamTimeout,
    // Links in here often expire within minutes.
    keep: const Duration(seconds: 45),
  );

  Future<List<Map<String, dynamic>>> subtitles(
    StremioAddon addon,
    String type,
    String id, {
    String? filename,
    int? videoSize,
    String? videoHash,
  }) => _list(
    StremioUrls.resource(addon.manifestUrl, 'subtitles', type, id, {
      'videoHash': ?videoHash,
      if (videoSize != null) 'videoSize': '$videoSize',
      'filename': ?filename,
    }),
    'subtitles',
    timeout: subtitleTimeout,
    keep: const Duration(minutes: 10),
  );

  void forget() => _cache.clear();

  Future<List<Map<String, dynamic>>> _list(
    Uri url,
    String key, {
    required Duration timeout,
    required Duration keep,
  }) async {
    try {
      return jsonMaps((await _cached(url, timeout: timeout, keep: keep))[key]);
    } on StremioException catch (e) {
      if (e.kind == StremioErrorKind.notFound) return const [];
      rethrow;
    }
  }

  /// Shares one request between callers asking for the same thing, and keeps
  /// the answer for [keep]. A failure is not kept.
  Future<Map<String, dynamic>> _cached(
    Uri url, {
    required Duration timeout,
    required Duration keep,
  }) async {
    final key = '$url';
    final hit = _cache[key];
    Future<Object?> value;
    if (hit != null && _now().isBefore(hit.until)) {
      value = hit.value;
    } else {
      value = _get(url, timeout);
      _cache.remove(key);
      _cache[key] = (until: _now().add(timeout + keep), value: value);
      while (_cache.length > 160) {
        _cache.remove(_cache.keys.first);
      }
      value.then<void>(
        (_) {
          if (identical(_cache[key]?.value, value)) {
            _cache[key] = (until: _now().add(keep), value: value);
          }
        },
        onError: (Object _) {
          if (identical(_cache[key]?.value, value)) _cache.remove(key);
        },
      );
    }
    final json = jsonMap(await value);
    if (json == null) throw const StremioException(StremioErrorKind.server);
    return json;
  }

  Future<Object?> _get(Uri url, Duration timeout) async {
    final cancel = CancelToken();
    try {
      return await _fetch(url, cancel).timeout(timeout);
    } on TimeoutException {
      cancel.cancel();
      throw const StremioException(StremioErrorKind.timeout);
    } on StremioException {
      rethrow;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      throw StremioException(switch (e.type) {
        DioExceptionType.badResponse when status == 404 || status == 410 =>
          StremioErrorKind.notFound,
        DioExceptionType.badResponse => StremioErrorKind.server,
        DioExceptionType.connectionTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.sendTimeout => StremioErrorKind.timeout,
        _ => StremioErrorKind.unreachable,
      }, status: status);
    } on FormatException {
      throw const StremioException(StremioErrorKind.server);
    } catch (_) {
      throw const StremioException(StremioErrorKind.unreachable);
    }
  }

  Future<Object?> _fetch(Uri url, CancelToken cancel) async {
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
    if (response.redirects.isNotEmpty &&
        !StremioUrls.isAllowed(response.realUri)) {
      cancel.cancel();
      throw const StremioException(StremioErrorKind.insecure);
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.data!.stream) {
      bytes.add(chunk);
      if (bytes.length > _maxBytes) {
        cancel.cancel();
        throw const StremioException(StremioErrorKind.server);
      }
    }
    final body = bytes.takeBytes();
    // A long series runs to a few megabytes, which would drop frames here.
    return body.length > 300 * 1024 ? compute(_decode, body) : _decode(body);
  }
}

Object? _decode(Uint8List body) =>
    jsonDecode(utf8.decode(body, allowMalformed: true));
