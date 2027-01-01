// Loading the next page wrote back the state it had started from: the reel on
// screen paused, and a like made meanwhile came off. And opening a title from
// a reel switched the whole app to the reel's source.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/shorts/domain/entities/short_entity.dart';
import 'package:soplay/features/shorts/domain/entities/short_like_result.dart';
import 'package:soplay/features/shorts/domain/entities/shorts_feed_result.dart';
import 'package:soplay/features/shorts/domain/repositories/shorts_repository.dart';
import 'package:soplay/features/shorts/domain/usecases/get_shorts_usecase.dart';
import 'package:soplay/features/shorts/domain/usecases/increase_short_view_usecase.dart';
import 'package:soplay/features/shorts/domain/usecases/toggle_short_like_usecase.dart';
import 'package:soplay/features/shorts/presentation/bloc/shorts_bloc.dart';
import 'package:soplay/features/shorts/presentation/bloc/shorts_event.dart';
import 'package:soplay/features/shorts/presentation/bloc/shorts_state.dart';
import 'package:soplay/features/shorts/presentation/pages/shorts_page.dart';

ShortEntity _short(int i) => ShortEntity(
  id: 's$i',
  title: 'Short $i',
  videoUrl: '',
  thumbnail: '',
  provider: 'other-source',
  contentUrl: 'https://example.org/$i',
  contentTitle: 'Title $i',
  contentThumbnail: '',
  likeCount: 0,
  viewCount: 0,
  likedByMe: false,
  tags: const [],
  createdAt: '',
);

class _Repo implements ShortsRepository {
  final pages = <Completer<Result<ShortsFeedResult>>>[];
  final viewed = <String>[];

  @override
  Future<Result<ShortsFeedResult>> getShortsFeed({
    String? cursor,
    String? query,
    int limit = 15,
  }) => (pages..add(Completer())).last.future;

  @override
  Future<Result<ShortLikeResult?>> toggleLike(String id) async =>
      const Success(ShortLikeResult(liked: true, likeCount: 1));

  @override
  Future<Result<void>> increaseView(String id) async {
    viewed.add(id);
    return const Success(null);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Hive implements HiveService {
  @override
  bool get isLoggedIn => true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Result<ShortsFeedResult> _page(int from, String? next) => Success(
  ShortsFeedResult(
    items: [for (var i = from; i < from + 5; i++) _short(i)],
    hasMore: next != null,
    nextCursor: next,
  ),
);

void main() {
  late _Repo repo;
  ShortsBloc build() => ShortsBloc(
    getShorts: GetShortsUseCase(repo),
    increaseView: IncreaseShortViewUseCase(repo),
    toggleLike: ToggleShortLikeUseCase(repo),
    hiveService: _Hive(),
  );
  Future<void> tick() => Future<void>.delayed(Duration.zero);

  setUp(() => repo = _Repo());

  group('the next page', () {
    late ShortsBloc bloc;
    ShortsLoaded loaded() => bloc.state as ShortsLoaded;

    setUp(() async {
      bloc = build()..add(const ShortsLoad());
      await tick();
      repo.pages.last.complete(_page(0, 'a'));
      await tick();
      bloc.add(const ShortsPageChanged(2));
      await tick();
      expect(loaded().loadingMore, isTrue);
    });
    tearDown(() => bloc.close());

    test('keeps the reel on screen and its like', () async {
      bloc.add(const ShortsPageChanged(3));
      bloc.add(const ShortsLikeToggled('s3'));
      await tick();
      repo.pages.last.complete(_page(5, null));
      await tick();
      expect(loaded().activeIndex, 3);
      expect(loaded().items[3].likedByMe, isTrue);
      expect(loaded().items, hasLength(10));
      expect(loaded().loadingMore, isFalse);
    });

    test('keeps them when it does not come', () async {
      bloc.add(const ShortsPageChanged(4));
      await tick();
      repo.pages.last.complete(Failure(Exception('offline')));
      await tick();
      expect(loaded().activeIndex, 4);
      expect(loaded().loadingMore, isFalse);
    });

    test('plays where the spinner was', () async {
      bloc.add(const ShortsPageChanged(5));
      await tick();
      repo.pages.last.complete(_page(5, null));
      await tick();
      expect(loaded().activeIndex, 5);
      expect(repo.viewed, contains('s5'));
    });

    test('is dropped after a refresh', () async {
      final stale = repo.pages.last;
      bloc.add(const ShortsRefresh());
      await tick();
      repo.pages.last.complete(_page(100, 'b'));
      await tick();
      stale.complete(_page(5, 'c'));
      await tick();
      expect(loaded().items.map((s) => s.id).first, 's100');
      expect(loaded().items, hasLength(5));
      expect(loaded().nextCursor, 'b');
    });
  });

  testWidgets('a title opens from its own source, the app keeps its', (
    tester,
  ) async {
    // _Hive throws on saveCurrentProvider.
    getIt.registerSingleton<HiveService>(_Hive());
    getIt.registerFactory<ShortsBloc>(build);
    addTearDown(getIt.reset);
    DetailArgs? opened;
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const ShortsPage(active: true, refreshTick: 0),
            ),
            GoRoute(
              path: '/detail',
              builder: (_, s) {
                opened = s.extra! as DetailArgs;
                return const SizedBox();
              },
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    repo.pages.last.complete(_page(0, null));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Title 0'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(opened?.contentUrl, 'https://example.org/0');
    expect(opened?.provider, 'other-source');
    await tester.pumpWidget(const SizedBox());
  });
}
