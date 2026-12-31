import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/my_list/data/models/list_folder_model.dart';
import 'package:soplay/features/my_list/domain/entities/list_folder.dart';

/// The active profile's folders, one row each, on this device.
class ListFolderStore {
  ListFolderStore({int Function()? clock})
    : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  final int Function() _clock;

  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// Told of changes made here, and not of those the account brought.
  VoidCallback? onEdited;

  /// As long as the account remembers a deletion.
  static const Duration _tombstoneLife = Duration(days: 180);

  Box get _box => Hive.box(ProfileScope.box(AppConstants.listFoldersBox));

  Iterable<ListFolder> _all() =>
      _box.values.map(_decode).nonNulls.toList(growable: false);

  static ListFolder? _decode(Object? raw) {
    if (raw is! String) return null;
    try {
      return ListFolderModel.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  /// Oldest first, so a folder keeps its place.
  List<ListFolder> folders() =>
      _all().where((f) => !f.isDeleted).toList()..sort((a, b) {
        final age = a.createdAt.compareTo(b.createdAt);
        return age != 0 ? age : a.id.compareTo(b.id);
      });

  ListFolder? _live(String id) {
    final folder = _decode(_box.get(id));
    return folder == null || folder.isDeleted ? null : folder;
  }

  /// What stands in the way of a folder called [name]. [renaming] is the id of
  /// one that is only changing its name.
  FolderIssue? check(String name, {String? renaming}) {
    final clean = ListFolder.cleanName(name);
    if (clean.isEmpty) return FolderIssue.blankName;
    if (clean.runes.length > ListFolder.maxName) return FolderIssue.longName;
    final others = folders().where((f) => f.id != renaming);
    if (others.any(
      (f) => ListFolder.nameKey(f.name) == ListFolder.nameKey(clean),
    )) {
      return FolderIssue.nameTaken;
    }
    return renaming == null && others.length >= ListFolder.maxFolders
        ? FolderIssue.tooManyFolders
        : null;
  }

  /// Null when [check] has something against it.
  Future<ListFolder?> create(String name, {FolderItem? withItem}) async {
    if (check(name) != null) return null;
    final now = _clock();
    final folder = ListFolder(
      id: ListFolder.newId(),
      name: ListFolder.cleanName(name),
      items: [?withItem],
      createdAt: now,
      updatedAt: now,
    );
    await _edit([folder]);
    return folder;
  }

  Future<bool> rename(String id, String name) async {
    final folder = _live(id);
    if (folder == null || check(name, renaming: id) != null) return false;
    await _edit([_touched(folder, name: ListFolder.cleanName(name))]);
    return true;
  }

  Future<void> delete(String id) async {
    final folder = _live(id);
    if (folder == null) return;
    final gone = _touched(folder, name: '', items: const []);
    await _edit([gone.copyWith(deletedAt: gone.updatedAt)]);
  }

  /// Puts [item] in the folder in place of whatever is there under [urls], the
  /// other addresses of the same title. False when the folder is full.
  Future<bool> put(
    String id,
    FolderItem item, {
    Set<String> urls = const {},
  }) async {
    final folder = _live(id);
    if (folder == null) return false;
    final others = _without(folder, {...urls, item.contentUrl});
    if (others.length >= ListFolder.maxItems) return false;
    await _edit([
      _touched(folder, items: [...others, item]),
    ]);
    return true;
  }

  Future<void> take(String id, Set<String> urls) async {
    final folder = _live(id);
    if (folder == null || !folder.holds(urls)) return;
    await _edit([_touched(folder, items: _without(folder, urls))]);
  }

  /// Takes a title out of every folder.
  Future<void> removeTitle(String contentUrl) => _edit([
    for (final folder in folders())
      if (folder.holds({contentUrl}))
        _touched(folder, items: _without(folder, {contentUrl})),
  ]);

  /// Every folder with a title at [fromUrl] has it at [to] from now on.
  Future<void> moveTitle(String fromUrl, FolderItem to) async {
    if (fromUrl == to.contentUrl) return;
    await _edit([
      for (final folder in folders())
        if (folder.holds({fromUrl}))
          _touched(
            folder,
            items: [
              ..._without(folder, {fromUrl, to.contentUrl}),
              to,
            ],
          ),
    ]);
  }

  static List<FolderItem> _without(ListFolder folder, Set<String> urls) => [
    for (final item in folder.items)
      if (!urls.contains(item.contentUrl)) item,
  ];

  /// Later than the version it was made from, whatever this device's clock
  /// says, or the account would take the edit for an old one.
  ListFolder _touched(
    ListFolder folder, {
    String? name,
    List<FolderItem>? items,
  }) => folder.copyWith(
    name: name,
    items: items,
    updatedAt: max(_clock(), folder.updatedAt + 1),
    synced: false,
  );

  Future<void> _edit(List<ListFolder> changed) async {
    if (changed.isEmpty) return;
    await _write(changed);
    onEdited?.call();
  }

  Future<void> _write(Iterable<ListFolder> changed) async {
    final saved = _box.putAll({
      for (final folder in changed)
        folder.id: jsonEncode(ListFolderModel.toLocal(folder)),
    });
    revision.value++;
    await saved;
  }

  /// What the account has yet to hear.
  List<ListFolder> pending() => [
    for (final folder in _all())
      if (!folder.synced) folder,
  ];

  /// Takes over [server], the account's whole set, given in answer to [sent]:
  /// the `updatedAt` each folder went up with.
  ///
  /// A folder edited since stays as it is here and is still [pending]. So is
  /// one the account does not know, or knows an older version of.
  Future<void> adopt(
    List<ListFolder> server, {
    Map<String, int> sent = const {},
  }) async {
    final theirs = {for (final folder in server) folder.id: folder};
    final changed = <ListFolder>[];
    final gone = <String>[];
    for (final mine in _all()) {
      final other = theirs.remove(mine.id);
      if (!mine.synced && sent[mine.id] != mine.updatedAt) {
        final age = _clock() - (mine.deletedAt ?? _clock());
        if (age > _tombstoneLife.inMilliseconds) gone.add(mine.id);
      } else if (other == null) {
        if (mine.isDeleted) {
          gone.add(mine.id);
        } else if (mine.synced) {
          changed.add(mine.copyWith(synced: false));
        }
      } else if (mine.synced && mine.updatedAt > other.updatedAt) {
        changed.add(mine.copyWith(synced: false));
      } else if (other.isDeleted) {
        gone.add(mine.id);
      } else {
        final next = _withLocalOnly(other, mine);
        if (!_same(mine, next)) changed.add(next);
      }
    }
    changed.addAll(
      theirs.values
          .where((folder) => !folder.isDeleted)
          .map((folder) => folder.copyWith(synced: true)),
    );
    if (changed.isEmpty && gone.isEmpty) return;
    final deleted = _box.deleteAll(gone);
    await _write(changed);
    await deleted;
  }

  static ListFolder _withLocalOnly(ListFolder other, ListFolder mine) {
    final has = {for (final item in other.items) item.contentUrl};
    return other.copyWith(
      synced: true,
      items: [
        ...other.items,
        for (final item in mine.items)
          if (!ListFolderModel.travels(item) && !has.contains(item.contentUrl))
            item,
      ],
    );
  }

  static bool _same(ListFolder a, ListFolder b) =>
      a.synced == b.synced &&
      a.updatedAt == b.updatedAt &&
      a.name == b.name &&
      listEquals(a.items, b.items);

  /// What a backup keeps, by key.
  Map<String, String> export() => {
    for (final folder in folders())
      folder.id: jsonEncode(ListFolderModel.toLocal(folder)),
  };

  /// Adds the folders of a backup to the ones here, and returns how many of
  /// them are here now.
  ///
  /// A folder that is gone comes back as a new one: under its old id the
  /// account, which knows it was deleted, would take it away again. [leaveOut]
  /// names the titles that no folder may show.
  Future<int> restore(
    Iterable<Object?> values, {
    required bool Function(String contentUrl) leaveOut,
  }) async {
    final here = {for (final folder in folders()) folder.id: folder};
    final changed = <String, ListFolder>{};
    var restored = 0;
    for (final saved in values.map(_decode).nonNulls) {
      if (saved.isDeleted ||
          saved.name.isEmpty ||
          saved.name.runes.length > ListFolder.maxName) {
        continue;
      }
      final items = [
        for (final item in saved.items)
          if (!leaveOut(item.contentUrl)) item,
      ];
      final target =
          here[saved.id] ??
          here.values
              .where(
                (f) =>
                    ListFolder.nameKey(f.name) ==
                    ListFolder.nameKey(saved.name),
              )
              .firstOrNull;
      if (target == null && here.length >= ListFolder.maxFolders) continue;
      restored++;
      final had = {
        for (final item in target?.items ?? const <FolderItem>[])
          item.contentUrl,
      };
      final joined = [
        ...?target?.items,
        ...items.where((item) => !had.contains(item.contentUrl)),
      ].take(ListFolder.maxItems).toList();
      if (target != null && joined.length == target.items.length) continue;
      final next = target != null
          ? _touched(target, items: joined)
          : ListFolder(
              id: ListFolder.newId(),
              name: saved.name,
              items: joined,
              createdAt: saved.createdAt,
              updatedAt: _clock(),
            );
      here[next.id] = changed[next.id] = next;
    }
    await _edit(changed.values.toList());
    return restored;
  }

  /// For sign-out: the account keeps its own.
  Future<void> clearLocalOnly() async {
    await _box.clear();
    revision.value++;
  }
}
