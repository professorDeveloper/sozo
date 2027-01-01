// What the account hears of My List: every change once, in order, also after
// the network came back, and never against what the viewer did last.
import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/auth/data/models/user_model.dart';
import 'package:soplay/features/detail/presentation/blocs/favorite_bloc/favorite_bloc.dart';
import 'package:soplay/features/detail/presentation/blocs/favorite_bloc/favorite_event.dart';
import 'package:soplay/features/detail/presentation/blocs/favorite_bloc/favorite_state.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_remote_data_source.dart';
import 'package:soplay/features/my_list/data/models/favorite_model.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/data/repositories/my_list_repository_impl.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/usecases/add_favorite_usecase.dart';
import 'package:soplay/features/my_list/domain/usecases/remove_favorite_usecase.dart';

const _url = 'https://src.test/frieren';
const _title = FavoriteEntity(
  provider: 'src',
  contentUrl: _url,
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

class _Account implements MyListRemoteDataSource {
  final calls = <String>[];
  final rows = <String>{};

  /// Runs while a question about the list is on its way.
  void Function()? asked;
  Object? error;
  Object? addError;
  Object? removeError;
  Completer<void>? hold;

  Future<void> _answer() async {
    await hold?.future;
    if (error != null) throw error!;
  }

  @override
  Future<void> addFavorite({
    required String provider,
    required String contentUrl,
    required String title,
    required String thumbnail,
  }) async {
    calls.add('add');
    await _answer();
    if (addError != null) throw addError!;
    rows.add(contentUrl);
  }

  @override
  Future<void> removeFavorite(String contentUrl) async {
    calls.add('remove');
    await _answer();
    if (removeError != null) throw removeError!;
    rows.remove(contentUrl);
  }

  @override
  Future<List<FavoriteModel>> getFavorites() async {
    final now = [
      for (final url in rows)
        FavoriteModel(
          provider: 'src',
          contentUrl: url,
          title: 'Frieren',
          thumbnail: 'p',
          addedAt: 1,
          synced: true,
        ),
    ];
    asked?.call();
    await _answer();
    return now;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late MyListLocalDataSource local;
  late _Hive hive;
  late _Account account;
  late StreamController<void> online;
  late MyListRepositoryImpl list;
  late DateTime now;

  setUp(() async {
    await getIt.reset();
    ProfileScope.reset();
    now = DateTime(2027);
    for (final box in [
      AppConstants.favoritesBox,
      AppConstants.privateFavoritesBox,
    ]) {
      await Hive.openBox(box, bytes: Uint8List(0));
    }
    getIt.registerSingleton<PrivateListService>(PrivateListService());
    local = MyListLocalDataSource();
    hive = _Hive();
    account = _Account();
    online = StreamController<void>.broadcast();
    list = MyListRepositoryImpl(
      account,
      local,
      hive,
      reconnects: online.stream,
      now: () => now,
    );
  });

  tearDown(() async {
    ProfileScope.reset();
    await online.close();
    await getIt.reset();
    await Hive.close();
  });

  test('saved on a slow network, the button still answers at once', () async {
    account.hold = Completer<void>();
    final bloc = FavoriteBloc(
      addFavorite: AddFavoriteUseCase(list),
      removeFavorite: RemoveFavoriteUseCase(list),
      local: local,
    );
    addTearDown(bloc.close);
    bool saved() => (bloc.state as FavoriteReady).isInList;
    void tap() => bloc.add(
      const FavoriteToggle(
        contentUrl: _url,
        provider: 'src',
        title: 'Frieren',
        thumbnail: 'p',
      ),
    );
    bloc.add(
      const FavoriteLoad(contentUrl: _url, provider: 'src', isFavorited: null),
    );
    await pumpEventQueue();

    tap();
    await pumpEventQueue();
    expect(saved(), isTrue);
    expect(account.calls, ['add']);

    tap();
    await pumpEventQueue();
    expect(saved(), isFalse);
    expect(local.getAll(), isEmpty);

    account.hold!.complete();
    await pumpEventQueue();
    expect(account.calls, ['add', 'remove']);
    expect(account.rows, isEmpty);
    expect(local.changes(), isEmpty);
  });

  test('two quick taps leave it as it was', () async {
    final bloc = FavoriteBloc(
      addFavorite: AddFavoriteUseCase(list),
      removeFavorite: RemoveFavoriteUseCase(list),
      local: local,
    );
    addTearDown(bloc.close);
    bloc.add(
      const FavoriteLoad(contentUrl: _url, provider: 'src', isFavorited: null),
    );
    for (var i = 0; i < 2; i++) {
      bloc.add(
        const FavoriteToggle(
          contentUrl: _url,
          provider: 'src',
          title: 'Frieren',
          thumbnail: 'p',
        ),
      );
    }
    await pumpEventQueue();
    expect((bloc.state as FavoriteReady).isInList, isFalse);
    expect(local.getAll(), isEmpty);
    expect(account.rows, isEmpty);
  });

  test('removed offline: it stays removed, here and there', () async {
    await list.addFavorite(_title);
    await pumpEventQueue();
    expect(account.rows, {_url});

    account.error = Exception('no network');
    await list.removeFavorite(_url);
    await pumpEventQueue();
    expect(account.rows, {_url});

    // Reading works again, the removal does not yet.
    account.error = null;
    account.removeError = Exception('busy');
    expect((await list.getFavorites()).getOrNull(), isEmpty);
    expect(account.rows, {_url});

    account.removeError = null;
    expect((await list.getFavorites()).getOrNull(), isEmpty);
    expect(account.rows, isEmpty);
    expect(local.changes(), isEmpty);
  });

  test('what could not be sent goes when the network is back', () async {
    account.error = Exception('no network');
    await list.addFavorite(_title);
    await pumpEventQueue();
    expect(local.getAll().single.synced, isFalse);

    account.error = null;
    online.add(null);
    await pumpEventQueue();
    expect(account.rows, {_url});
    expect(local.getAll().single.synced, isTrue);
    expect(local.changes(), isEmpty);
  });

  test('a change the account refuses does not hold up the next', () async {
    account.error = DioException(
      requestOptions: RequestOptions(),
      response: Response(requestOptions: RequestOptions(), statusCode: 404),
    );
    await list.removeFavorite('https://src.test/gone');
    await pumpEventQueue();
    account.error = null;
    await list.addFavorite(_title);
    await pumpEventQueue();
    expect(account.rows, {_url});
    expect(local.changes(), isEmpty);
  });

  test(
    'removed while the list was on its way, it is not brought back',
    () async {
      await list.addFavorite(_title);
      await pumpEventQueue();
      account.hold = Completer<void>();
      final shown = list.getFavorites();
      await pumpEventQueue();
      await list.removeFavorite(_url);
      account.hold!.complete();
      expect((await shown).getOrNull(), isEmpty);
      expect(account.rows, isEmpty);
    },
  );

  test('a guest leaves nothing to send, and signing out forgets', () async {
    hive.signedIn = false;
    await list.addFavorite(_title);
    expect(local.changes(), isEmpty);
    expect(account.calls, isEmpty);

    hive.signedIn = true;
    account.error = Exception('no network');
    await list.removeFavorite(_url);
    await pumpEventQueue();
    expect(local.changes(), hasLength(1));
    await local.clearLocalOnly();
    expect(local.changes(), isEmpty);
  });

  group('with another device on the same account', () {
    String url(int i) => 'https://src.test/$i';
    Set<String> here() => {for (final m in local.getAll()) m.contentUrl};
    Future<void> save(int i, {bool synced = true}) => local.add(
      FavoriteEntity(
        provider: 'src',
        contentUrl: url(i),
        title: '$i',
        thumbnail: '',
      ),
      synced: synced,
      addedAt: i,
    );

    test('a new install takes what the account has', () async {
      account.rows.addAll([url(1), url(2)]);
      await list.syncAfterLogin();
      expect(here(), {url(1), url(2)});
      expect(account.calls, isEmpty);
    });

    test('removed over there, it goes here and is not sent back', () async {
      await save(1);
      await save(2);
      account.rows.add(url(1));
      await list.syncAfterLogin();
      expect(here(), {url(1)});
      expect(account.rows, {url(1)});
      expect(account.calls, isEmpty);
    });

    test('opening My List is enough for it to go', () async {
      await save(1);
      await save(2);
      account.rows.add(url(1));
      expect((await list.getFavorites()).getOrNull(), hasLength(1));
    });

    test('saved signed out, it goes up and stays', () async {
      await save(1, synced: false);
      await save(2, synced: false);
      account.rows.add(url(3));
      await list.syncAfterLogin();
      expect(here(), {url(1), url(2), url(3)});
      expect(account.rows, {url(1), url(2), url(3)});
      expect(local.getAll().every((m) => m.synced), isTrue);
    });

    test('saved offline, it outlives an account that lacks it', () async {
      account.error = Exception('no network');
      await list.addFavorite(_title);
      await pumpEventQueue();
      await list.syncAfterLogin();
      expect(here(), {_url});

      // The list can be read again before the title could be sent.
      account
        ..error = null
        ..rows.add(url(1))
        ..addError = Exception('busy');
      await list.syncAfterLogin();
      expect(here(), {_url, url(1)});

      account.addError = null;
      await list.syncAfterLogin();
      expect(account.rows, {_url, url(1)});
    });

    test('saved again here and removed there: it is kept', () async {
      await save(1);
      account
        ..rows.add(url(2))
        ..addError = Exception('no network');
      await list.addFavorite(local.getAll().single);
      await pumpEventQueue();
      await list.syncAfterLogin();
      expect(here(), {url(1), url(2)});
      account.addError = null;
      await list.syncAfterLogin();
      expect(account.rows, {url(1), url(2)});
    });

    test('sent while the list was on its way, it is not missed', () async {
      account
        ..rows.add(url(1))
        ..addError = Exception('no network');
      await list.addFavorite(_title);
      await pumpEventQueue();
      // The network comes back after the account wrote its answer.
      account.asked = () {
        unawaited(local.dropChange(local.changes().single));
        unawaited(local.markSynced(_url));
      };
      await list.getFavorites();
      expect(here(), {_url, url(1)});
    });

    test('an error takes nothing', () async {
      await save(1);
      for (final error in [
        Exception('no network'),
        const FormatException('not a list'),
      ]) {
        account.error = error;
        await list.syncAfterLogin();
        expect(here(), {url(1)});
      }
    });

    test('an empty account is believed when it is so twice', () async {
      await save(1);
      await save(2);
      await list.syncAfterLogin();
      await list.getFavorites();
      expect(here(), {url(1), url(2)});
      expect(account.calls, isEmpty, reason: 'nor is anything sent back');

      now = now.add(MyListRepositoryImpl.emptyWait);
      await list.getFavorites();
      expect(here(), isEmpty);
    });

    test('a mistake in between does not count', () async {
      await save(1);
      await list.getFavorites();
      account.rows.add(url(1));
      await list.getFavorites();

      now = now.add(MyListRepositoryImpl.emptyWait);
      account.rows.clear();
      await list.getFavorites();
      expect(here(), {url(1)});
    });

    test('what a full account had no room for stays here', () async {
      for (var i = 0; i < MyListRemoteDataSource.capacity + 2; i++) {
        await save(i);
        if (i > 1) account.rows.add(url(i));
      }
      await list.syncAfterLogin();
      expect(here(), hasLength(MyListRemoteDataSource.capacity + 2));
      expect(account.calls, isEmpty, reason: 'it would push others out');

      // One removed over there: that one goes, the two stay, now with room
      // for the newer of them.
      account.rows.remove(url(50));
      await list.syncAfterLogin();
      expect(here(), isNot(contains(url(50))));
      expect(here(), containsAll([url(0), url(1)]));
      expect(account.rows, contains(url(1)));
      expect(account.rows, isNot(contains(url(0))));
    });

    test('an answer for the profile that left changes nothing', () async {
      final theirs = await Hive.openBox(
        '${AppConstants.favoritesBox}__p_kid',
        bytes: Uint8List(0),
      );
      await save(1);
      account.rows.add(url(2));
      account.asked = () => ProfileScope.set(namespace: 'kid');
      await list.syncAfterLogin();
      expect(theirs.isEmpty, isTrue);
      ProfileScope.reset();
      expect(here(), {url(1)});
    });
  });
}
