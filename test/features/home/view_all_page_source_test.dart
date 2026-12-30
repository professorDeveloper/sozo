// A genre opened from a title belongs to that title's source, whatever the
// source chosen on Home.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/domain/entities/view_all_paging_entity.dart';
import 'package:soplay/features/home/domain/repositories/home_repository.dart';
import 'package:soplay/features/home/domain/usecase/view_all_usecase.dart';
import 'package:soplay/features/home/presentation/bloc/view_all/view_all_bloc.dart';
import 'package:soplay/features/home/presentation/pages/home_view_all_page.dart';
import 'package:soplay/features/home/presentation/widgets/view_all_widgets.dart';

class _Home implements HomeRepository {
  final asked = <String?>[];
  bool down = true;

  @override
  Future<Result<ViewAllPagingEntity>> loadViewAll({
    required String key,
    required String slug,
    int page = 1,
    String? provider,
  }) async {
    asked.add(provider);
    if (down) return Failure(Exception('offline'));
    return Success(
      ViewAllPagingEntity(
        page: 1,
        totalPages: 1,
        provider: provider ?? 'home',
        items: [
          MovieEntity.brief(
            title: 'Dune',
            url: 'https://b.test/dune',
            provider: 'b',
          ),
        ],
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  testWidgets('Retry and the posters stay with the source it was opened for', (
    tester,
  ) async {
    final home = _Home();
    getIt.registerFactory(() => ViewAllBloc(useCase: ViewAllUseCase(home)));
    addTearDown(getIt.reset);
    Object? opened;
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const HomeViewAllPage(
                keyCat: 'genre',
                slug: 'drama',
                title: 'Drama',
                provider: 'b',
              ),
            ),
            GoRoute(
              path: '/detail',
              builder: (_, state) {
                opened = state.extra;
                return const SizedBox();
              },
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    home.down = false;
    tester.widget<ViewAllErrorView>(find.byType(ViewAllErrorView)).onRetry();
    await tester.pump(const Duration(seconds: 1));
    expect(home.asked.toSet(), {'b'});

    await tester.tap(find.text('Dune'));
    await tester.pump(const Duration(seconds: 1));
    expect((opened! as DetailArgs).provider, 'b');
  });
}
