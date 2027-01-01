// A source's Home is on screen when the source has answered, whatever the
// genres do, and another source's rows do not stand under its name for long.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/home/domain/entities/home_data_entity.dart';
import 'package:soplay/features/home/domain/entities/view_all_paging_entity.dart';
import 'package:soplay/features/home/domain/repositories/home_repository.dart';
import 'package:soplay/features/home/domain/usecase/home_usecase.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_bloc.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_event.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_state.dart';
import 'package:soplay/features/search/domain/entities/genre_entity.dart';

final _drama = GenreEntity(provider: '', slug: 'drama', image: '', url: '');

class _Repo implements HomeRepository {
  Completer<Result<HomeDataEntity>> home = Completer();
  Completer<Result<List<GenreEntity>>> genres = Completer();

  @override
  Future<Result<HomeDataEntity>> loadHome() => home.future;

  @override
  Future<Result<List<GenreEntity>>> loadGenres() => genres.future;

  @override
  Future<Result<ViewAllPagingEntity>> loadViewAll({
    required String key,
    required String slug,
    int page = 1,
    String? provider,
  }) => throw UnimplementedError();

  void answer(String provider) => home.complete(
    Success(
      HomeDataEntity(
        provider: provider,
        banner: const [],
        sections: const [],
        categories: const [],
        genres: const [],
      ),
    ),
  );

  void next() {
    home = Completer();
    genres = Completer();
  }
}

void main() {
  late String current;
  late _Repo repo;

  void run(void Function(FakeAsync time, HomeBloc bloc) body) =>
      fakeAsync((time) {
        current = 'first';
        repo = _Repo();
        final bloc = HomeBloc(
          useCase: HomeUseCase(repo),
          currentProvider: () => current,
        )..add(HomeLoad());
        time.flushMicrotasks();
        repo.answer('first');
        repo.genres.complete(Success([_drama]));
        time.flushMicrotasks();
        expect((bloc.state as HomeLoaded).genres, [_drama]);

        repo.next();
        current = 'second';
        bloc.add(HomeLoad(silent: true));
        time.flushMicrotasks();
        body(time, bloc);
        bloc.close();
        time.flushMicrotasks();
      });

  String shown(HomeBloc bloc) => (bloc.state as HomeLoaded).homeData.provider;

  test('the rows do not wait for slow genres, which come in later', () {
    run((time, bloc) {
      repo.answer('second');
      time.elapse(const Duration(seconds: 1));
      expect(shown(bloc), 'second');
      expect((bloc.state as HomeLoaded).genres, isEmpty);

      time.elapse(const Duration(seconds: 20));
      repo.genres.complete(Success([_drama]));
      time.flushMicrotasks();
      expect((bloc.state as HomeLoaded).genres, [_drama]);
    });
  });

  test('genres that fail late leave the rows alone', () {
    run((time, bloc) {
      repo.answer('second');
      time.elapse(const Duration(seconds: 25));
      repo.genres.complete(Failure(Exception('504')));
      time.flushMicrotasks();
      expect(shown(bloc), 'second');
    });
  });

  test('genres that are quick come in with the rows, in one step', () {
    run((time, bloc) {
      final seen = <HomeState>[];
      bloc.stream.listen(seen.add);
      repo.answer('second');
      time.elapse(const Duration(milliseconds: 200));
      repo.genres.complete(Success([_drama]));
      time.elapse(const Duration(seconds: 2));
      expect(seen, hasLength(1));
      expect((seen.single as HomeLoaded).genres, [_drama]);
    });
  });

  test('a slow source clears the other source\'s rows', () {
    run((time, bloc) {
      time.elapse(const Duration(seconds: 1));
      expect(shown(bloc), 'first');
      time.elapse(const Duration(seconds: 1));
      expect(bloc.state, isA<HomeLoading>());

      time.elapse(const Duration(seconds: 28));
      repo.home.complete(Failure(Exception('blocked')));
      time.flushMicrotasks();
      expect(bloc.state, isA<HomeError>());
    });
  });
}
