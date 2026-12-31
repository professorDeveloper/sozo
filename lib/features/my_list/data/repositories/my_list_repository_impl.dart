import 'dart:async';

import 'package:dio/dio.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_remote_data_source.dart';
import 'package:soplay/features/my_list/data/list_folder_sync.dart';
import 'package:soplay/features/my_list/data/models/favorite_model.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/repositories/my_list_repository.dart';

/// Saves here first. The account hears of it afterwards, one change at a time
/// and only the last word on each title, so that a slow add cannot land after
/// the remove that undid it. What it could not be told is kept and tried again.
class MyListRepositoryImpl implements MyListRepository {
  MyListRepositoryImpl(
    this.remote,
    this.local,
    this.hive, {
    this.folders,
    Stream<void>? reconnects,
  }) {
    reconnects?.listen((_) => unawaited(_tellAccount()));
  }

  final MyListRemoteDataSource remote;
  final MyListLocalDataSource local;
  final HiveService hive;

  /// A title is in a folder only while it is in My List.
  final ListFolderSync? folders;

  Future<void>? _telling;
  int _edits = 0;

  @override
  Future<Result<List<FavoriteEntity>>> getFavorites() async {
    if (!hive.isLoggedIn) {
      return Success(local.getAll());
    }
    try {
      for (var tries = 0; tries < 3; tries++) {
        await _tellAccount();
        final before = _edits;
        final server = await remote.getFavorites();
        // Something was saved or removed while this was on its way.
        if (before != _edits) continue;
        await _takeOver(server);
        break;
      }
      return Success(local.getAll());
    } catch (_) {
      return Success(local.getAll());
    }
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
        try {
          if (change.saved) {
            await remote.addFavorite(
              provider: entity.provider,
              contentUrl: entity.contentUrl,
              title: entity.title,
              thumbnail: entity.thumbnail,
            );
            await local.markSynced(entity.contentUrl);
          } else {
            await remote.removeFavorite(entity.contentUrl);
          }
        } catch (e) {
          if (!_refused(e)) return;
        }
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

  Future<void> _takeOver(List<FavoriteModel> server) {
    final removed = {
      for (final c in local.changes())
        if (!c.saved) c.entity.contentUrl,
    };
    return local.upsertAll(
      server.where((e) => !removed.contains(e.contentUrl)),
    );
  }

  @override
  Future<void> syncAfterLogin() async {
    if (!hive.isLoggedIn) return;
    unawaited(folders?.sync());
    try {
      await _tellAccount();
      final server = await remote.getFavorites();
      bool existsOnServer(FavoriteModel candidate) {
        for (final s in server) {
          if (s.provider == candidate.provider &&
              s.contentUrl == candidate.contentUrl) {
            return true;
          }
        }
        for (final s in server) {
          if (s.contentUrl == candidate.contentUrl) return true;
        }
        return false;
      }

      for (final item in local.getAll()) {
        if (existsOnServer(item)) continue;
        try {
          await remote.addFavorite(
            provider: item.provider,
            contentUrl: item.contentUrl,
            title: item.title,
            thumbnail: item.thumbnail,
          );
          await local.markSynced(item.contentUrl);
        } catch (_) {}
      }
      await _takeOver(server);
    } catch (_) {}
  }
}
