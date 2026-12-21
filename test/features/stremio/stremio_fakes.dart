import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:soplay/features/stremio/data/stremio_addon_store.dart';
import 'package:soplay/features/stremio/data/stremio_client.dart';
import 'package:soplay/features/stremio/domain/stremio_addon.dart';
import 'package:soplay/features/stremio/domain/stremio_manifest.dart';
import 'package:soplay/features/stremio/domain/stremio_urls.dart';

/// Answers by address (host and path, still encoded). An int is a status, a
/// string a raw body, a Future is waited for, and an unknown address is a 404.
class FakeAddons implements HttpClientAdapter {
  FakeAddons([Map<String, Object?>? routes]) : routes = routes ?? {};

  final Map<String, Object?> routes;
  final List<Uri> requests = [];

  static String keyOf(Uri uri) => '${uri.authority}${uri.path}';

  int asked(String key) => requests.where((u) => keyOf(u) == key).length;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.uri);
    Object? body = routes[keyOf(options.uri)] ?? 404;
    if (body is Object? Function(Uri)) body = body(options.uri);
    if (body is Future) body = await body;
    if (body is int) return ResponseBody.fromString('', body);
    return ResponseBody.fromString(
      body is String ? body : jsonEncode(body),
      200,
    );
  }

  @override
  void close({bool force = false}) {}
}

StremioClient fakeClient(FakeAddons addons, {DateTime Function()? now}) =>
    StremioClient(dio: Dio()..httpClientAdapter = addons, now: now);

Map<String, dynamic> manifestJson({
  String id = 'org.films',
  String name = 'Films',
  List<Object> resources = const ['catalog', 'meta', 'stream'],
  List<String> types = const ['movie', 'series'],
  List<String>? idPrefixes,
  List<Map<String, dynamic>> catalogs = const [],
  Map<String, dynamic> hints = const {},
}) => {
  'id': id,
  'name': name,
  'version': '1.2.0',
  'description': 'About $name',
  'types': types,
  'idPrefixes': ?idPrefixes,
  'resources': resources,
  'catalogs': catalogs,
  'behaviorHints': hints,
};

Map<String, dynamic> catalogJson(
  String type,
  String id, {
  String? name,
  List<Map<String, dynamic>> extra = const [],
}) => {'type': type, 'id': id, 'name': ?name, 'extra': extra};

StremioAddon addonAt(
  String url,
  Map<String, dynamic> manifest, {
  bool enabled = true,
}) {
  final m = StremioManifest.parse(manifest);
  return StremioAddon(
    id: StremioUrls.addonId(m.id, url),
    manifestUrl: url,
    manifest: m,
    enabled: enabled,
  );
}

Future<StremioAddonStore> storeWith(List<StremioAddon> addons) async {
  final store = StremioAddonStore(box: () => null);
  for (final a in addons) {
    await store.add(a.manifestUrl, a.manifest);
    if (!a.enabled) await store.setEnabled(a.id, false);
  }
  return store;
}
