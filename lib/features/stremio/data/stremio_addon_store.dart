import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/features/stremio/domain/stremio_addon.dart';
import 'package:soplay/features/stremio/domain/stremio_manifest.dart';
import 'package:soplay/features/stremio/domain/stremio_urls.dart';

/// The addons added on this device, in the person's order. Encrypted: a
/// configured addon's address can hold a key.
class StremioAddonStore {
  StremioAddonStore({Box<dynamic>? Function()? box}) : _box = box ?? _openBox;

  static const String boxName = 'stremio_box';
  static const String _addonsKey = 'addons';

  static Box<dynamic>? _openBox() =>
      Hive.isBoxOpen(boxName) ? Hive.box(boxName) : null;

  final Box<dynamic>? Function() _box;

  /// Used when the box could not be opened, so the session still works.
  String? _memory;

  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  String? _parsedFrom;
  List<StremioAddon> _parsed = const [];

  List<StremioAddon> addons() {
    final box = _box();
    final raw = box == null ? _memory : box.get(_addonsKey);
    if (raw is! String || raw.isEmpty) return const [];
    if (raw == _parsedFrom) return _parsed;
    var list = const <StremioAddon>[];
    try {
      final json = jsonDecode(raw);
      if (json is List) {
        list = List.unmodifiable([
          for (final e in json) ?StremioAddon.fromJson(e),
        ]);
      }
    } catch (_) {}
    _parsedFrom = raw;
    return _parsed = list;
  }

  List<StremioAddon> enabled() => [
    for (final a in addons())
      if (a.enabled) a,
  ];

  /// Takes the bare id or the `st:` one.
  StremioAddon? byId(String id) {
    final bare = id.startsWith(StremioAddon.prefix)
        ? id.substring(StremioAddon.prefix.length)
        : id;
    for (final a in addons()) {
      if (a.id == bare) return a;
    }
    return null;
  }

  /// The addon already holding this manifest's id, whatever its address.
  StremioAddon? installedAs(StremioManifest manifest, String manifestUrl) {
    for (final a in addons()) {
      if (a.manifest.id == manifest.id) return a;
    }
    return byId(StremioUrls.addonId(manifest.id, manifestUrl));
  }

  /// Adds the addon, or gives one already here its new address and manifest,
  /// keeping its id, place and switch.
  Future<StremioAddon> add(String manifestUrl, StremioManifest manifest) async {
    final existing = installedAs(manifest, manifestUrl);
    final addon =
        existing?.copyWith(manifestUrl: manifestUrl, manifest: manifest) ??
        StremioAddon(
          id: StremioUrls.addonId(manifest.id, manifestUrl),
          manifestUrl: manifestUrl,
          manifest: manifest,
        );
    await _persist(
      existing == null
          ? [...addons(), addon]
          : [for (final a in addons()) a.id == addon.id ? addon : a],
    );
    return addon;
  }

  Future<void> setEnabled(String id, bool enabled) => _persist([
    for (final a in addons()) a.id == id ? a.copyWith(enabled: enabled) : a,
  ]);

  /// Moves the addon at [from] to where [to] is now.
  Future<void> move(int from, int to) async {
    final list = [...addons()];
    if (from < 0 || from >= list.length || from == to) return;
    final addon = list.removeAt(from);
    list.insert(to.clamp(0, list.length), addon);
    await _persist(list);
  }

  Future<void> remove(String id) => _persist([
    for (final a in addons())
      if (a.id != id) a,
  ]);

  Future<void> _persist(List<StremioAddon> list) async {
    final raw = jsonEncode([for (final a in list) a.toJson()]);
    final box = _box();
    if (box == null) {
      _memory = raw;
    } else {
      await box.put(_addonsKey, raw);
    }
    revision.value++;
  }
}
