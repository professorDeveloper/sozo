import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/widgets/app_tab_bar.dart';
import 'package:soplay/features/anilist/data/anilist_api.dart';
import 'package:soplay/features/anilist/data/anilist_link_store.dart';
import 'package:soplay/features/anilist/data/anilist_service.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/detail/data/title_relations.dart';
import 'package:soplay/features/detail/data/tmdb_relations.dart';
import 'package:soplay/features/detail/domain/entities/record_info.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_about_tab.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_empty_state.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_relations_tab.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_tab_strip.dart';

/// A lookup that fails as AniList's really does under a rate limit: by
/// throwing out of `searchMedia`, not by answering with an empty list.
class _Api implements AnilistApi {
  int searches = 0;
  bool fails = true;

  @override
  Future<List<AnilistMedia>> searchMedia(
    String query, {
    String type = 'ANIME',
    int perPage = 10,
    int page = 1,
  }) async {
    searches++;
    if (fails) throw Exception('429 Too Many Requests');
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Anilist implements AnilistService {
  _Anilist(this.api);

  @override
  final AnilistApi api;

  @override
  bool get isConnected => false;

  @override
  String? get token => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Links implements AnilistLinkStore {
  @override
  int? mediaIdFor(String provider, String contentUrl) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Api api;

  setUp(() {
    api = _Api();
    getIt
      ..registerSingleton<AnilistService>(_Anilist(api))
      ..registerSingleton<AnilistLinkStore>(_Links())
      ..registerSingleton<Dio>(Dio())
      ..registerSingleton<TitleRelations>(
        TitleRelations(
          anilist: () => getIt<AnilistService>().api,
          links: () => getIt<AnilistLinkStore>(),
          tmdb: () => TmdbRelations(getIt<Dio>()),
        ),
      );
  });
  tearDown(() async => getIt.reset());

  testWidgets('a failed relations lookup offers Retry, not "no relations"', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DetailRelationsTab(
              // An `mn:` provider is a reader, so the tab goes straight to
              // AniList and never reaches TMDB — which would need a real
              // network.
              query: RelationsQuery(
                provider: 'mn:fixture',
                contentUrl: 'https://example.invalid/1',
                title: 'Fixture',
                isSerial: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(api.searches, 1);
    // The failure says so, rather than claiming the title has no relations.
    expect(find.text('detail.relations_failed'), findsOneWidget);
    expect(find.text('detail.no_relations'), findsNothing);
    expect(find.text('general.retry'), findsOneWidget);

    api.fails = false;
    await tester.tap(find.text('general.retry'));
    await tester.pumpAndSettle();

    expect(api.searches, 2);
    // Answered, with nothing in it: now it IS an absence, and says so.
    expect(find.text('detail.no_relations'), findsOneWidget);
    expect(find.text('general.retry'), findsNothing);
  });

  testWidgets('an About tab with nothing in it says so', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DetailAboutTab(record: RecordInfo(anilistId: 1)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // It used to be a SizedBox.shrink, which in a pane the detail page
    // stretches to the window height is a viewport-tall void.
    expect(find.byType(DetailEmptyState), findsOneWidget);
    expect(find.text('detail.no_about'), findsOneWidget);
  });

  test('the tab strip publishes its real height, not the framework guess', () {
    expect(
      DetailTabStrip.height,
      AppTabBar.stripHeight + AppTabBar.dividerHeight,
    );
    // kTextTabBarHeight is 48; the strip is 49. The page used to leave room
    // for the former.
    expect(DetailTabStrip.height, isNot(kTextTabBarHeight));
  });
}
