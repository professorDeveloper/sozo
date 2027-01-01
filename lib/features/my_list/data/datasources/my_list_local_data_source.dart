import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/my_list/data/models/favorite_model.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';

/// A change the account has not been told of yet.
class MyListChange {
  const MyListChange({
    required this.saved,
    required this.entity,
    required this.at,
  });

  final bool saved;
  final FavoriteEntity entity;
  final int at;

  Map<String, dynamic> toJson() => {
    'saved': saved,
    'at': at,
    'provider': entity.provider,
    'contentUrl': entity.contentUrl,
    'title': entity.title,
    'thumbnail': entity.thumbnail,
  };

  factory MyListChange.fromJson(Map json) => MyListChange(
    saved: json['saved'] == true,
    at: (json['at'] as num?)?.toInt() ?? 0,
    entity: FavoriteEntity(
      provider: '${json['provider'] ?? ''}',
      contentUrl: '${json['contentUrl'] ?? ''}',
      title: '${json['title'] ?? ''}',
      thumbnail: '${json['thumbnail'] ?? ''}',
    ),
  );
}

class MyListLocalDataSource {
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  Box get _box => Hive.box(ProfileScope.box(AppConstants.favoritesBox));

  String _key(String provider, String contentUrl) => '$provider::$contentUrl';

  /// A list among the titles, which are strings.
  static const String changesKey = '__changes__';

  /// What the account has yet to hear, oldest first.
  List<MyListChange> changes() {
    final raw = _box.get(changesKey);
    if (raw is! List) return const [];
    return [
      for (final e in raw)
        if (e is Map) MyListChange.fromJson(e),
    ];
  }

  /// Only the last word on a title is kept.
  Future<void> addChange(MyListChange change) => addChanges([change]);

  Future<void> addChanges(List<MyListChange> added) {
    final urls = {for (final c in added) c.entity.contentUrl};
    return _putChanges([
      ...changes().where((c) => !urls.contains(c.entity.contentUrl)),
      ...added,
    ]);
  }

  Future<void> dropChange(MyListChange change) => _putChanges([
    ...changes().where(
      (c) =>
          c.entity.contentUrl != change.entity.contentUrl || c.at != change.at,
    ),
  ]);

  Future<void> _putChanges(List<MyListChange> changes) => changes.isEmpty
      ? _box.delete(changesKey)
      : _box.put(changesKey, [for (final c in changes) c.toJson()]);

  static const String _emptySinceKey = '__empty_since__';

  /// When the account first answered that it holds nothing, while there are
  /// titles here that it used to hold.
  DateTime? emptySince() {
    final raw = _box.get(_emptySinceKey);
    return raw is int ? DateTime.fromMillisecondsSinceEpoch(raw) : null;
  }

  Future<void> setEmptySince(DateTime? at) async {
    if (at != null) {
      await _box.put(_emptySinceKey, at.millisecondsSinceEpoch);
    } else if (_box.containsKey(_emptySinceKey)) {
      await _box.delete(_emptySinceKey);
    }
  }

  List<FavoriteModel> getAll() {
    final items = <FavoriteModel>[];
    for (final key in _box.keys) {
      try {
        final raw = _box.get(key);
        if (raw is String) {
          items.add(
            FavoriteModel.fromJson(jsonDecode(raw) as Map<String, dynamic>),
          );
        }
      } catch (_) {}
    }
    items.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    return items;
  }

  bool isFavorite(String provider, String contentUrl) =>
      _box.containsKey(_key(provider, contentUrl));

  bool isFavoriteByUrl(String contentUrl) {
    for (final key in _box.keys) {
      try {
        final raw = _box.get(key);
        if (raw is! String) continue;
        final model = FavoriteModel.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
        if (model.contentUrl == contentUrl) return true;
      } catch (_) {}
    }
    return false;
  }

  /// Files what is saved under [fromUrl] as [to], keeping its date. False when
  /// nothing is saved there.
  Future<bool> move(String fromUrl, FavoriteEntity to) async {
    final old = getAll().where((m) => m.contentUrl == fromUrl).firstOrNull;
    if (old == null || fromUrl == to.contentUrl) return false;
    if (!isFavoriteByUrl(to.contentUrl)) {
      await add(to, addedAt: old.addedAt);
    }
    await removeByUrl(fromUrl);
    return true;
  }

  Future<void> add(
    FavoriteEntity e, {
    bool synced = false,
    int? addedAt,
  }) async {
    final model = FavoriteModel(
      provider: e.provider,
      contentUrl: e.contentUrl,
      title: e.title,
      thumbnail: e.thumbnail,
      description: e.description,
      addedAt: addedAt ?? DateTime.now().millisecondsSinceEpoch,
      synced: synced,
    );
    await _box.put(_key(e.provider, e.contentUrl), jsonEncode(model.toJson()));
    revision.value++;
  }

  Future<void> markSynced(String contentUrl) async {
    final updates = <dynamic, String>{};
    for (final key in _box.keys) {
      try {
        final raw = _box.get(key);
        if (raw is! String) continue;
        final model = FavoriteModel.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
        if (model.contentUrl != contentUrl || model.synced) continue;
        updates[key] = jsonEncode(_withSynced(model).toJson());
      } catch (_) {}
    }
    if (updates.isEmpty) return;
    for (final entry in updates.entries) {
      await _box.put(entry.key, entry.value);
    }
    revision.value++;
  }

  Map<dynamic, FavoriteModel> _synced() {
    final out = <dynamic, FavoriteModel>{};
    for (final key in _box.keys) {
      try {
        final raw = _box.get(key);
        if (raw is! String) continue;
        final model = FavoriteModel.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
        if (model.synced) out[key] = model;
      } catch (_) {}
    }
    return out;
  }

  /// What the account is known to hold.
  Set<String> syncedUrls() => {
    for (final model in _synced().values) model.contentUrl,
  };

  /// Takes [urls] off the device, except for what was saved here since.
  Future<void> removeSynced(Set<String> urls) async {
    if (urls.isEmpty) return;
    final keys = [
      for (final e in _synced().entries)
        if (urls.contains(e.value.contentUrl)) e.key,
    ];
    if (keys.isEmpty) return;
    await _box.deleteAll(keys);
    revision.value++;
  }

  /// The account no longer holds [urls], and this device goes on doing so.
  Future<void> markUnsynced(Set<String> urls) async {
    if (urls.isEmpty) return;
    final rows = {
      for (final e in _synced().entries)
        if (urls.contains(e.value.contentUrl))
          e.key: jsonEncode({...e.value.toJson(), 'synced': false}),
    };
    if (rows.isEmpty) return;
    await _box.putAll(rows);
    revision.value++;
  }

  FavoriteModel _withSynced(FavoriteModel m) => FavoriteModel(
    provider: m.provider,
    contentUrl: m.contentUrl,
    title: m.title,
    thumbnail: m.thumbnail,
    description: m.description,
    addedAt: m.addedAt,
    synced: true,
  );

  Future<void> removeByUrl(String contentUrl) async {
    final keysToDelete = <dynamic>[];
    for (final key in _box.keys) {
      try {
        final raw = _box.get(key);
        if (raw is! String) continue;
        final model = FavoriteModel.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
        if (model.contentUrl == contentUrl) keysToDelete.add(key);
      } catch (_) {}
    }
    for (final key in keysToDelete) {
      await _box.delete(key);
    }
    revision.value++;
  }

  /// Merges the server's list into the local cache.
  ///
  /// [revision] is bumped only when something actually changed. It was bumped
  /// unconditionally, and My List refreshes on every bump — so a refresh wrote
  /// the same rows back, bumped, and refreshed again. The loop ran as fast as
  /// the network allowed until the server answered 429.

  /// Drops the whole local cache without recording anything to sync.
  ///
  /// For sign-out. These rows came down from the account and go back up on the
  /// next sign-in (see MyListRepositoryImpl, which upserts the server list),
  /// so nothing is lost — but leaving them means the next person to open the
  /// app sees the previous account's saved titles.
  ///
  /// Deliberately not a delete-per-row: a row removed the ordinary way is
  /// queued as a change to push, and pushing a delete for every saved title
  /// would empty the account rather than the device.
  Future<void> clearLocalOnly() async {
    await _box.clear();
    revision.value++;
  }

  Future<void> upsertAll(Iterable<FavoriteEntity> items) async {
    final box = _box;
    final rows = <String, String>{};
    for (final e in items) {
      final key = _key(e.provider, e.contentUrl);
      if (box.containsKey(key)) {
        try {
          final raw = box.get(key);
          if (raw is String) {
            final existing = FavoriteModel.fromJson(
              jsonDecode(raw) as Map<String, dynamic>,
            );
            if (!existing.synced) {
              rows[key] = jsonEncode(_withSynced(existing).toJson());
            }
          }
        } catch (_) {}
        continue;
      }
      final model = FavoriteModel(
        provider: e.provider,
        contentUrl: e.contentUrl,
        title: e.title,
        thumbnail: e.thumbnail,
        description: e.description,
        addedAt: e is FavoriteModel && e.addedAt > 0
            ? e.addedAt
            : DateTime.now().millisecondsSinceEpoch,
        synced: true,
      );
      rows[key] = jsonEncode(model.toJson());
    }
    if (rows.isEmpty) return;
    await box.putAll(rows);
    revision.value++;
  }
}
