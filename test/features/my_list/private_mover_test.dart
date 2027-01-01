// A title made private is kept nowhere else, here or in the account.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/auth/data/models/user_model.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_remote_data_source.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/data/repositories/my_list_repository_impl.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/usecases/add_favorite_usecase.dart';
import 'package:soplay/features/my_list/domain/usecases/remove_favorite_usecase.dart';
import 'package:soplay/features/private_list/data/private_mover.dart';
import 'package:soplay/features/tracker/data/follow_service.dart';
import 'package:soplay/features/user_lists/domain/entities/user_list_kind.dart';
import 'package:soplay/features/user_lists/domain/repositories/user_lists_repository.dart';

const _url = 'https://src.test/frieren';
const _alias = 'https://anilist.co/anime/1';
const _title = FavoriteEntity(
  provider: 'src',
  contentUrl: _url,
  title: 'Frieren',
  thumbnail: 'p',
);

class _Hive implements HiveService {
  @override
  bool get isLoggedIn => true;
  @override
  bool get isIncognito => false;
  @override
  UserModel? getUser() => null;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Account implements MyListRemoteDataSource {
  final calls = <String>[];
  @override
  Future<void> addFavorite({
    required String provider,
    required String contentUrl,
    required String title,
    required String thumbnail,
  }) async => calls.add('add $contentUrl');
  @override
  Future<void> removeFavorite(String contentUrl) async =>
      calls.add('remove $contentUrl');
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Follows implements FollowService {
  final urls = <String>{};
  @override
  bool isFollowed(String contentUrl) => urls.contains(contentUrl);
  @override
  Future<void> unfollow(String contentUrl) async => urls.remove(contentUrl);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Lists implements UserListsRepository {
  final kinds = <String, UserListKind>{};
  @override
  bool contains(UserListKind kind, String contentUrl) =>
      kinds[contentUrl] == kind;
  @override
  Future<Result<void>> remove(UserListKind kind, String contentUrl) async {
    kinds.remove(contentUrl);
    return const Success<void>(null);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late MyListLocalDataSource local;
  late PrivateListService private;
  late HistoryService history;
  late _Account account;
  late _Follows follows;
  late _Lists lists;
  late PrivateMover mover;

  setUp(() async {
    for (final box in [
      AppConstants.favoritesBox,
      AppConstants.privateFavoritesBox,
      AppConstants.historyBox,
    ]) {
      await Hive.openBox(box, bytes: Uint8List(0));
    }
    local = MyListLocalDataSource();
    private = PrivateListService();
    history = HistoryService();
    account = _Account();
    follows = _Follows();
    lists = _Lists();
    final repository = MyListRepositoryImpl(account, local, _Hive());
    mover = PrivateMover(
      private: private,
      addFavorite: AddFavoriteUseCase(repository),
      removeFavorite: RemoveFavoriteUseCase(repository),
      history: history,
      follows: follows,
      lists: lists,
    );
  });

  tearDown(Hive.close);

  test(
    'it leaves the account, the history, the follows and the lists',
    () async {
      await local.add(_title, synced: true);
      follows.urls.add(_alias);
      lists.kinds[_url] = UserListKind.values.first;
      await history.save(
        const HistoryItem(
          contentUrl: _url,
          provider: 'src',
          title: 'Frieren',
          positionMs: 1000,
          durationMs: 9000,
          watchedAt: 1,
        ),
      );

      expect(await mover.moveIn(_title, {_url, _alias}), isTrue);
      await pumpEventQueue();
      expect(private.contains(_url), isTrue);
      expect(local.getAll(), isEmpty);
      expect(account.calls, contains('remove $_url'));
      expect(account.calls.where((c) => c.startsWith('add')), isEmpty);
      expect(history.get(_url), isNull);
      expect(follows.urls, isEmpty);
      expect(lists.kinds, isEmpty);
    },
  );

  test('played from its other address, it still leaves no history', () async {
    await mover.moveIn(_title, {_url, _alias});
    const played = HistoryItem(
      contentUrl: _alias,
      provider: 'src',
      title: 'Frieren',
      positionMs: 1000,
      durationMs: 9000,
      watchedAt: 1,
    );
    getIt.registerSingleton<PrivateListService>(private);
    addTearDown(getIt.reset);
    await history.save(played);
    expect(history.getAll(), isEmpty);
    expect(private.getAll().single.contentUrl, _url);

    await private.alsoAt(_url, {'https://third.test'});
    expect(private.contains('https://third.test'), isTrue);
    expect(private.contains(_alias), isTrue);

    await mover.moveOut(_title, {_alias});
    expect(private.getAll(), isEmpty);
    expect(private.contains(_alias), isFalse);
  });

  test('its source settled, the entry moves there whole', () async {
    await private.add(_title, addedAt: 5, aliases: {_alias});
    await private.move(
      _url,
      const FavoriteEntity(
        provider: 'src',
        contentUrl: _alias,
        title: 'Frieren',
        thumbnail: 'p',
      ),
    );
    expect(private.getAll().single.contentUrl, _alias);
    expect(private.contains(_url), isFalse);
  });

  test('nothing to tell when it was only saved', () async {
    await local.add(_title);
    expect(await mover.moveIn(_title, {_url}), isFalse);
  });

  test('back in My List, it is in the account again', () async {
    await private.add(_title);
    await mover.moveOut(_title, {_url, _alias});
    await pumpEventQueue();
    expect(private.contains(_url), isFalse);
    expect(local.isFavoriteByUrl(_url), isTrue);
    expect(account.calls, ['add $_url']);
  });
}
