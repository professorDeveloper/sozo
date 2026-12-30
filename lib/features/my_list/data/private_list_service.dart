import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/my_list/data/models/favorite_model.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';

class PrivateListService {
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  bool _unlocked = false;

  bool get isUnlockedForSession => _unlocked;

  void markUnlocked() => _unlocked = true;

  void lock() => _unlocked = false;

  Box get _box => Hive.box(ProfileScope.box(AppConstants.privateFavoritesBox));

  List<FavoriteEntity> getAll() {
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

  /// Whether a title is private at [contentUrl], or at one of the addresses it
  /// is also known by.
  bool contains(String contentUrl) => _keyOf(contentUrl) != null;

  String? _keyOf(String url) {
    if (_box.containsKey(url)) return url;
    for (final key in _box.keys) {
      if (_aliasesAt(key).contains(url)) return '$key';
    }
    return null;
  }

  Set<String> _aliasesAt(Object? key) {
    final raw = _box.get(key);
    if (raw is! String || !raw.contains('"$_aliases"')) return const {};
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      return {for (final url in json[_aliases] as List) '$url'};
    } catch (_) {
      return const {};
    }
  }

  static const String _aliases = 'aliases';

  /// Remembers that the private title at [contentUrl] is played from [urls]
  /// too, so none of them is written to history.
  Future<void> alsoAt(String contentUrl, Set<String> urls) async {
    final raw = _box.get(contentUrl);
    if (raw is! String) return;
    final known = _aliasesAt(contentUrl);
    final all = known.union(urls.difference({contentUrl, ''}));
    if (all.length == known.length) return;
    final json = jsonDecode(raw) as Map<String, dynamic>;
    await _box.put(
      contentUrl,
      jsonEncode({...json, _aliases: all.toList()}),
    );
    revision.value++;
  }

  /// Files what is kept under [fromUrl] as [to], keeping its date.
  Future<void> move(String fromUrl, FavoriteEntity to) async {
    if (fromUrl == to.contentUrl) return;
    final raw = _box.get(fromUrl);
    if (raw is! String) return;
    if (!_box.containsKey(to.contentUrl)) {
      final old = jsonDecode(raw) as Map<String, dynamic>;
      await add(
        to,
        addedAt: (old['addedAt'] as num?)?.toInt(),
        aliases: _aliasesAt(fromUrl),
      );
    }
    await _box.delete(fromUrl);
    revision.value++;
  }

  Future<void> add(
    FavoriteEntity e, {
    int? addedAt,
    Set<String> aliases = const {},
  }) async {
    final model = FavoriteModel(
      provider: e.provider,
      contentUrl: e.contentUrl,
      title: e.title,
      thumbnail: e.thumbnail,
      description: e.description,
      addedAt: addedAt ?? DateTime.now().millisecondsSinceEpoch,
    );
    final others = aliases.difference({e.contentUrl, ''});
    await _box.put(
      e.contentUrl,
      jsonEncode({
        ...model.toJson(),
        if (others.isNotEmpty) _aliases: others.toList(),
      }),
    );
    revision.value++;
  }

  Future<void> remove(String contentUrl) async {
    await _box.delete(_keyOf(contentUrl) ?? contentUrl);
    revision.value++;
  }

  Future<void> clearAll() async {
    await _box.clear();
    revision.value++;
  }
}
