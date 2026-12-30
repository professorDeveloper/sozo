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
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Account implements MyListRemoteDataSource {
  final calls = <String>[];
  final rows = <String>{};
  Object? error;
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

  setUp(() async {
    await getIt.reset();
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
    );
  });

  tearDown(() async {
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
}
