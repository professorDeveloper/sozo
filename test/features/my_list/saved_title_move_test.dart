// A title saved, followed or given a status under its catalogue's address goes
// along when its source is found, here and on the server.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/auth/data/models/user_model.dart';
import 'package:soplay/features/detail/domain/services/saved_title_mover.dart';
import 'package:soplay/features/detail/presentation/blocs/favorite_bloc/favorite_bloc.dart';
import 'package:soplay/features/detail/presentation/blocs/favorite_bloc/favorite_event.dart';
import 'package:soplay/features/detail/presentation/blocs/favorite_bloc/favorite_state.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_remote_data_source.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/data/repositories/my_list_repository_impl.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/usecases/add_favorite_usecase.dart';
import 'package:soplay/features/my_list/domain/usecases/remove_favorite_usecase.dart';
import 'package:soplay/features/tracker/data/follow_service.dart';
import 'package:soplay/features/tracker/domain/entities/followed_title.dart';
import 'package:soplay/features/user_lists/domain/entities/user_list_kind.dart';
import 'package:soplay/features/user_lists/domain/repositories/user_lists_repository.dart';

const _catalogue = FavoriteEntity(
  provider: 'cat:anilist',
  contentUrl: 'https://anilist.co/anime/1',
  title: 'Frieren',
  thumbnail: 'p',
);
const _source = FavoriteEntity(
  provider: 'src',
  contentUrl: 'https://src.test/frieren',
  title: 'Frieren',
  thumbnail: 'p',
);

class _Hive implements HiveService {
  bool signedIn = true;
  @override
  bool get isLoggedIn => signedIn;
  @override
  UserModel? getUser() => null;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Remote implements MyListRemoteDataSource {
  final calls = <String>[];

  @override
  Future<void> addFavorite({
    required String provider,
    required String contentUrl,
    required String title,
    required String thumbnail,
  }) async => calls.add('add $provider $contentUrl');

  @override
  Future<void> removeFavorite(String contentUrl) async =>
      calls.add('remove $contentUrl');

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Follows implements FollowService {
  final moved = <String>[];
  @override
  FollowedTitle? get(String contentUrl) => FollowedTitle(
    contentUrl: contentUrl,
    provider: 'cat:anilist',
    title: 'T',
    thumbnail: '',
  );
  @override
  Future<void> move(
    String from, {
    required String contentUrl,
    required String provider,
  }) async => moved.add('$from > $provider $contentUrl');
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Lists implements UserListsRepository {
  final kinds = <String, UserListKind>{};

  @override
  bool contains(UserListKind kind, String contentUrl) =>
      kinds[contentUrl] == kind;
  @override
  Future<Result<void>> add(UserListKind kind, FavoriteEntity entity) async {
    kinds[entity.contentUrl] = kind;
    return const Success<void>(null);
  }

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
  late _Hive hive;
  late _Remote remote;
  late _Follows follows;
  late _Lists lists;
  late MyListRepositoryImpl repository;
  late SavedTitleMover mover;
  var serverWatches = false;

  setUp(() async {
    serverWatches = false;
    await getIt.reset();
    for (final box in [
      AppConstants.favoritesBox,
      AppConstants.privateFavoritesBox,
    ]) {
      await Hive.openBox(box, bytes: Uint8List(0));
    }
    local = MyListLocalDataSource();
    private = PrivateListService();
    hive = _Hive();
    remote = _Remote();
    follows = _Follows();
    lists = _Lists();
    repository = MyListRepositoryImpl(remote, local, hive);
    getIt.registerSingleton<PrivateListService>(private);
    mover = SavedTitleMover(
      myList: repository,
      private: private,
      follows: follows,
      lists: lists,
      serverWatches: (_) => serverWatches,
    );
  });

  tearDown(() async {
    await getIt.reset();
    await Hive.close();
  });

  Future<void> move() async {
    await mover.move([_catalogue.contentUrl], _source);
    await pumpEventQueue();
  }

  test('a saved title moves with its date, on the server too', () async {
    await local.add(_catalogue, addedAt: 1000);
    await move();
    final row = local.getAll().single;
    expect(row.contentUrl, _source.contentUrl);
    expect(row.provider, 'src');
    expect(row.addedAt, 1000);
    expect(remote.calls, [
      'add src ${_source.contentUrl}',
      'remove ${_catalogue.contentUrl}',
    ]);
  });

  test('saved under both, only the old row goes', () async {
    await local.add(_catalogue, addedAt: 1000);
    await local.add(_source, addedAt: 2000);
    await move();
    expect(local.getAll().single.addedAt, 2000);
    expect(remote.calls, ['remove ${_catalogue.contentUrl}']);
  });

  test('a guest moves on the device alone', () async {
    hive.signedIn = false;
    await local.add(_catalogue);
    await move();
    expect(local.isFavoriteByUrl(_source.contentUrl), isTrue);
    expect(remote.calls, isEmpty);
  });

  test('a follow the server pushes for stays where the server sees it', () async {
    const extension = FavoriteEntity(
      provider: 'cs:x',
      contentUrl: 'https://ext.test/a',
      title: 'T',
      thumbnail: '',
    );
    serverWatches = true;
    await mover.move([_catalogue.contentUrl], extension);
    expect(follows.moved, isEmpty);

    await mover.move([_catalogue.contentUrl], _source);
    expect(follows.moved, hasLength(1), reason: 'the server reaches this one');

    serverWatches = false;
    await mover.move([_catalogue.contentUrl], extension);
    expect(follows.moved, hasLength(2));
  });

  test('a title that was never saved stays that way', () async {
    await move();
    expect(local.getAll(), isEmpty);
    expect(remote.calls, isEmpty);
    expect(lists.kinds, isEmpty);
  });

  test('a private title stays private, and is not sent anywhere', () async {
    await private.add(_catalogue, addedAt: 1000);
    await move();
    expect(private.contains(_source.contentUrl), isTrue);
    expect(private.contains(_catalogue.contentUrl), isFalse);
    expect(local.getAll(), isEmpty);
    expect(remote.calls, isEmpty);
  });

  test('a status moves, unless the source already has one', () async {
    final [first, second, ...] = UserListKind.values;
    lists.kinds[_catalogue.contentUrl] = first;
    await move();
    expect(lists.kinds, {_source.contentUrl: first});

    lists.kinds
      ..clear()
      ..[_catalogue.contentUrl] = first
      ..[_source.contentUrl] = second;
    await move();
    expect(lists.kinds, {_source.contentUrl: second});
  });

  test('a follow is handed on', () async {
    await move();
    expect(follows.moved, [
      '${_catalogue.contentUrl} > src ${_source.contentUrl}',
    ]);
  });

  test('the button knows a title by both addresses, and clears both', () async {
    await local.add(_catalogue);
    final bloc = FavoriteBloc(
      addFavorite: AddFavoriteUseCase(repository),
      removeFavorite: RemoveFavoriteUseCase(repository),
      local: local,
    );
    bloc.add(
      FavoriteLoad(
        contentUrl: _source.contentUrl,
        provider: 'src',
        isFavorited: null,
        aliases: {_catalogue.contentUrl},
      ),
    );
    await pumpEventQueue();
    expect((bloc.state as FavoriteReady).isInList, isTrue);

    bloc.add(
      FavoriteToggle(
        contentUrl: _source.contentUrl,
        provider: 'src',
        title: 'Frieren',
        thumbnail: '',
      ),
    );
    await pumpEventQueue();
    expect((bloc.state as FavoriteReady).isInList, isFalse);
    expect(local.getAll(), isEmpty);
    await bloc.close();
  });
}
