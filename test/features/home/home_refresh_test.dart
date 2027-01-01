// A refresh that fails keeps the Home it was to refresh, and only that one:
// never another source's rows, and never another profile's.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/home/domain/entities/home_data_entity.dart';
import 'package:soplay/features/home/domain/repositories/home_repository.dart';
import 'package:soplay/features/home/domain/usecase/home_usecase.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_bloc.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_event.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_state.dart';
import 'package:soplay/features/search/domain/entities/genre_entity.dart';

class _Repo implements HomeRepository {
  final calls = <Completer<Result<HomeDataEntity>>>[];

  @override
  Future<Result<HomeDataEntity>> loadHome() {
    calls.add(Completer());
    return calls.last.future;
  }

  @override
  Future<Result<List<GenreEntity>>> loadGenres() async => const Success([]);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late _Repo repo;
  late HomeBloc bloc;
  late HiveService hive;
  late List<HomeState> seen;
  var source = 'a';

  setUp(() async {
    await getIt.reset();
    ProfileScope.reset();
    for (final box in [AppConstants.authBox, AppConstants.settingsBox]) {
      await Hive.openBox(box, bytes: Uint8List(0));
    }
    getIt.registerSingleton<HiveService>(hive = HiveService());
    source = 'a';
    repo = _Repo();
    bloc = HomeBloc(useCase: HomeUseCase(repo), currentProvider: () => source);
    seen = [];
    bloc.stream.listen(seen.add);
  });

  tearDown(() async {
    await bloc.close();
    ProfileScope.reset();
    await getIt.reset();
    await Hive.close();
  });

  Future<void> load({bool silent = true}) async {
    bloc.add(HomeLoad(silent: silent));
    await pumpEventQueue();
  }

  Future<void> answer(Completer<Result<HomeDataEntity>> call, String rows) {
    call.complete(
      Success(
        HomeDataEntity(
          provider: rows,
          banner: const [],
          sections: const [],
          categories: const [],
          genres: const [],
        ),
      ),
    );
    return pumpEventQueue();
  }

  Future<void> fail() {
    repo.calls.last.complete(Failure(Exception('timeout')));
    return pumpEventQueue();
  }

  String rows() => (bloc.state as HomeLoaded).homeData.provider;

  test('it stays, and every failure is told', () async {
    await load();
    await answer(repo.calls.last, 'rows');
    seen.clear();
    for (var i = 1; i <= 2; i++) {
      await load();
      await fail();
      expect(seen, hasLength(i), reason: 'whoever pulled is waiting for it');
      expect(seen.last, isA<HomeRefreshFailed>());
      expect(rows(), 'rows');
    }
    await load();
    await answer(repo.calls.last, 'newer rows');
    expect(bloc.state, isNot(isA<HomeRefreshFailed>()));
    expect(rows(), 'newer rows');
  });

  test('another source that fails is an error, not the old rows', () async {
    await load();
    await answer(repo.calls.last, 'a');
    source = 'b';
    await load();
    await fail();
    expect(bloc.state, isA<HomeError>());
  });

  test('a profile switched to does not get the answer for the one '
      'before', () async {
    await hive.setShowAdultContent(true);
    await load(silent: false);
    ProfileScope.set(namespace: 'kid', remoteId: 'kid', kids: true);
    await load();
    expect(repo.calls, hasLength(2), reason: 'asked again, as the child');

    await answer(repo.calls.first, '18+');
    expect(bloc.state, isA<HomeLoading>());
    await answer(repo.calls.last, 'cartoons');
    expect(rows(), 'cartoons');
  });

  test('nor does its Home stay up, loading or failed', () async {
    await load();
    await answer(repo.calls.last, '18+');
    ProfileScope.set(namespace: 'kid', remoteId: 'kid', kids: true);
    await load();
    expect(bloc.state, isA<HomeLoading>());
    await fail();
    expect(bloc.state, isA<HomeError>());
  });

  test('turning 18+ off takes the rows away at once', () async {
    await hive.setShowAdultContent(true);
    await load();
    await answer(repo.calls.last, '18+');
    await hive.setShowAdultContent(false);
    await load();
    expect(bloc.state, isA<HomeLoading>());
  });
}
