// A relation opens in the catalogue it came from: TMDB and AniList number
// their titles separately.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_next_title.dart';

void main() {
  Future<(String, String)> open(WidgetTester tester, AnilistRelation r) async {
    late DetailArgs opened;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => TextButton(
            onPressed: () => openRelationRecord(context, r),
            child: const Text('go'),
          ),
        ),
        GoRoute(
          path: '/detail',
          builder: (_, state) {
            opened = state.extra! as DetailArgs;
            return const SizedBox();
          },
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    return (opened.contentUrl, opened.provider!);
  }

  testWidgets('a film of a TMDB collection', (tester) async {
    expect(
      await open(
        tester,
        const AnilistRelation(
          id: 604,
          relationType: 'SEQUEL',
          title: 'The Matrix Reloaded',
          format: 'MOVIE',
        ),
      ),
      ('https://www.themoviedb.org/movie/604', 'cat:tmdb'),
    );
  });

  testWidgets('a series of TMDB', (tester) async {
    expect(
      await open(
        tester,
        const AnilistRelation(
          id: 60059,
          relationType: 'SPIN_OFF',
          title: 'Better Call Saul',
          format: 'TV',
        ),
      ),
      ('https://www.themoviedb.org/tv/60059', 'cat:tmdb'),
    );
  });

  testWidgets('an anime of AniList', (tester) async {
    expect(
      await open(
        tester,
        const AnilistRelation(
          id: 20958,
          relationType: 'SEQUEL',
          title: 'Attack on Titan Season 2',
          type: 'ANIME',
          format: 'TV',
        ),
      ),
      ('https://anilist.co/anime/20958', 'cat:anilist'),
    );
  });
}
