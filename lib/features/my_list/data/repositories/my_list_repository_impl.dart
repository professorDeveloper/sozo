import 'dart:async';
import 'dart:math' show max;

import 'package:dio/dio.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_remote_data_source.dart';
import 'package:soplay/features/my_list/data/list_folder_sync.dart';
import 'package:soplay/features/my_list/data/models/favorite_model.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/repositories/my_list_repository.dart';

/// Saves here first. The account hears of it afterwards, one change at a time
/// and only the last word on each title, so that a slow add cannot land after
/// the remove that undid it. What it could not be told is kept and tried again.
///
/// A row the account has had and no longer has was removed on another device,
/// and goes here too. One it was never told of is this device's own: it is
/// sent, and nothing the account answers removes it.
class MyListRepositoryImpl implements MyListRepository {
  MyListRepositoryImpl(
    this.remote,
    this.local,
    this.hive, {
    this.folders,
    Stream<void>? reconnects,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    reconnects?.listen((_) => unawaited(_tellAccount()));
  }

  final MyListRemoteDataSource remote;
  final MyListLocalDataSource local;
  final HiveService hive;

  /// A title is in a folder only while it is in My List.
  final ListFolderSync? folders;

  final DateTime Function() _now;

  /// An empty account is believed when it is still empty this much later. Said
  /// once by mistake, it would take the whole list off the device.
  static const Duration emptyWait = Duration(minutes: 10);

  Future<void>? _telling;
  int _edits = 0;

  Object _whose() => (hive.getUser()?.id, ProfileScope.namespace);

  @override
  Future<Result<List<FavoriteEntity>>> getFavorites() async {
    if (!hive.isLoggedIn) {
      return Success(local.getAll());
    }
    try {
      await _pull();
    } catch (_) {}
    return Success(local.getAll());
  }

  /// Takes over what the account holds. Returns how many titles that is, or
  /// null when its answer could not be used.
  Future<int?> _pull() async {
    for (var tries = 0; tries < 3; tries++) {
      await _tellAccount();
      final whose = _whose();
      final before = _edits;
      final had = local.syncedUrls();
      final server = await remote.getFavorites();
      if (whose != _whose()) return null;
      // Something was saved or removed while this was on its way.
      if (before != _edits) continue;
      await _takeOver(server, had);
      return server.length;
    }
    return null;
  }

  @override
  Future<Result<void>> addFavorite(FavoriteEntity entity) async {
    await _noteChange(entity, saved: true);
    await local.add(entity, synced: false);
    unawaited(_tellAccount());
    return Success<void>(null);
  }

  @override
  Future<Result<void>> removeFavorite(String contentUrl) async {
    await _noteChange(_bare(contentUrl), saved: false);
    await local.removeByUrl(contentUrl);
    await folders?.store.removeTitle(contentUrl);
    unawaited(_tellAccount());
    return Success<void>(null);
  }

  @override
  Future<void> moveFavorite(String fromUrl, FavoriteEntity to) async {
    final alreadyThere = local.isFavoriteByUrl(to.contentUrl);
    if (!local.isFavoriteByUrl(fromUrl) || fromUrl == to.contentUrl) return;
    if (!alreadyThere) await _noteChange(to, saved: true);
    await _noteChange(_bare(fromUrl), saved: false);
    await folders?.store.moveTitle(fromUrl, (
      provider: to.provider,
      contentUrl: to.contentUrl,
    ));
    await local.move(fromUrl, to);
    unawaited(_tellAccount());
  }

  static FavoriteEntity _bare(String contentUrl) => FavoriteEntity(
    provider: '',
    contentUrl: contentUrl,
    title: '',
    thumbnail: '',
  );

  /// Before the list itself changes: My List asks the account again whenever
  /// it does, and would bring back what was just removed.
  Future<void> _noteChange(FavoriteEntity entity, {required bool saved}) async {
    if (!hive.isLoggedIn) return;
    _edits++;
    await local.addChange(
      MyListChange(
        saved: saved,
        entity: entity,
        at: DateTime.now().microsecondsSinceEpoch,
      ),
    );
  }

  Future<void> _tellAccount() {
    if (!hive.isLoggedIn) return Future.value();
    return _telling ??= Future.microtask(_tell);
  }

  Future<void> _tell() async {
    try {
      while (hive.isLoggedIn) {
        final change = local.changes().firstOrNull;
        if (change == null) return;
        final entity = change.entity;
        final whose = _whose();
        try {
          if (change.saved) {
            await remote.addFavorite(
              provider: entity.provider,
              contentUrl: entity.contentUrl,
              title: entity.title,
              thumbnail: entity.thumbnail,
            );
            if (whose != _whose()) return;
            await local.markSynced(entity.contentUrl);
          } else {
            await remote.removeFavorite(entity.contentUrl);
          }
        } catch (e) {
          if (!_refused(e)) return;
        }
        if (whose != _whose()) return;
        await local.dropChange(change);
      }
    } catch (_) {
      // The box was closed under it: a change of profile.
    } finally {
      _telling = null;
    }
  }

  /// Asking again would get the same answer.
  static bool _refused(Object error) =>
      error is DioException &&
      const {400, 404, 409, 422}.contains(error.response?.statusCode);

  /// [had] is what the account was known to hold before it was asked.
  ///
  /// Nothing is awaited until every change is made: in between, the viewer
  /// could remove a title or another profile come in.
  Future<void> _takeOver(List<FavoriteModel> server, Set<String> had) {
    final changes = local.changes();
    final theirs = {for (final e in server) e.contentUrl};
    final gone = had.difference({
      ...theirs,
      for (final c in changes)
        if (c.saved) c.entity.contentUrl,
    });
    final removed = {
      for (final c in changes)
        if (!c.saved) c.entity.contentUrl,
    };
    final now = _now();
    final since = local.emptySince();
    final doubted = server.isEmpty && gone.isNotEmpty;
    final believed =
        !doubted || since != null && now.difference(since).abs() >= emptyWait;
    return Future.wait([
      if (server.length >= MyListRemoteDataSource.capacity)
        // A full account drops its oldest titles to make room for new ones,
        // and what is missing may be one of those.
        local.markUnsynced(gone)
      else if (believed)
        local.removeSynced(gone),
      if (believed)
        local.setEmptySince(null)
      else if (since == null)
        local.setEmptySince(now),
      local.upsertAll(server.where((e) => !removed.contains(e.contentUrl))),
    ]);
  }

  @override
  Future<void> syncAfterLogin() async {
    if (!hive.isLoggedIn) return;
    unawaited(folders?.sync());
    try {
      final held = await _pull();
      if (held == null) return;
      await _queueUnsent(room: MyListRemoteDataSource.capacity - held);
      await _tellAccount();
    } catch (_) {}
  }

  /// What was saved signed out, or given up on before. Only as much as fits:
  /// more would push out the account's oldest titles.
  Future<void> _queueUnsent({required int room}) {
    final queued = {for (final c in local.changes()) c.entity.contentUrl};
    final unsent = local
        .getAll()
        .where((m) => !m.synced && !queued.contains(m.contentUrl))
        .take(max(0, room))
        .toList();
    if (unsent.isEmpty) return Future.value();
    _edits++;
    final at = _now().microsecondsSinceEpoch;
    return local.addChanges([
      for (final item in unsent.reversed)
        MyListChange(saved: true, entity: item, at: at),
    ]);
  }
}
