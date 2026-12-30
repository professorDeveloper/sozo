import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:soplay/core/di/injection.dart';
import 'package:soplay/features/anilist/data/anilist_api.dart';
import 'package:soplay/features/anilist/data/anilist_link_store.dart';
import 'package:soplay/features/anilist/data/anilist_service.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/detail/data/title_relations.dart';
import 'package:soplay/features/detail/data/tmdb_relations.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_relations_tab.dart';

class _Api implements AnilistApi {
  List<AnilistMedia> found = const [];
  List<AnilistRelation> related = const [];
  bool fails = false;
  final searched = <(String, String)>[];
  final relationsOf = <int>[];

  @override
  Future<List<AnilistMedia>> searchMedia(
    String query, {
    String type = 'ANIME',
    int perPage = 10,
  }) async {
    searched.add((query, type));
    return found;
  }

  @override
  Future<List<AnilistRelation>> relations(int mediaId) async {
    relationsOf.add(mediaId);
    if (fails) throw const AnilistException('429');
    return related;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Anilist implements AnilistService {
  _Anilist(this.api);
  @override
  final AnilistApi api;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Links implements AnilistLinkStore {
  @override
  int? mediaIdFor(String provider, String contentUrl) => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Answers each path from [routes]; anything else is a 502.
class _Tmdb implements HttpClientAdapter {
  final Map<String, Object> routes = {};
  final asked = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    asked.add(options.path);
    final body = routes[options.path];
    return ResponseBody.fromString(
      jsonEncode(body ?? {}),
      body == null ? 502 : 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _sequel = AnilistRelation(
  id: 9,
  relationType: 'SEQUEL',
  title: 'The Second Season',
  format: 'TV',
  year: 2024,
);

void main() {
  late _Api api;
  late _Tmdb tmdb;
  var page = 0;

  setUp(() {
    api = _Api();
    tmdb = _Tmdb();
    getIt
      ..registerSingleton<AnilistService>(_Anilist(api))
      ..registerSingleton<AnilistLinkStore>(_Links())
      ..registerSingleton<Dio>(Dio()..httpClientAdapter = tmdb)
      ..registerSingleton<TitleRelations>(
        TitleRelations(
          anilist: () => getIt<AnilistService>().api,
          links: () => getIt<AnilistLinkStore>(),
          tmdb: () => TmdbRelations(getIt<Dio>()),
        ),
      );
  });
  tearDown(() async => getIt.reset());

  Future<void> pump(
    WidgetTester tester, {
    required String provider,
    String title = 'Frieren',
    int? tmdbId,
    int? anilistId,
    bool? isAnime,
    double textScale = 1,
  }) async {
    page++;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: SingleChildScrollView(
              child: DetailRelationsTab(
                query: RelationsQuery(
                  provider: provider,
                  contentUrl: 'https://example.invalid/$page',
                  title: title,
                  isSerial: true,
                  tmdbId: tmdbId,
                  anilistId: anilistId,
                  isAnime: isAnime,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'AniList down on a page with a known id is a failure with Retry',
    (tester) async {
      api
        ..fails = true
        ..related = const [_sequel];
      await pump(tester, provider: 'cat:anilist', anilistId: 7);
      expect(find.text('detail.relations_failed'), findsOneWidget);
      expect(find.text('detail.no_relations'), findsNothing);

      api.fails = false;
      await tester.tap(find.text('general.retry'));
      await tester.pumpAndSettle();
      expect(api.relationsOf, [7, 7]);
      expect(find.text('The Second Season'), findsOneWidget);
    },
  );

  testWidgets('TMDB down and nothing on AniList is a failure as well', (
    tester,
  ) async {
    await pump(tester, provider: 'vidapi');
    expect(find.text('detail.relations_failed'), findsOneWidget);
  });

  testWidgets('a manga is looked up as a manga, not as its anime', (
    tester,
  ) async {
    api
      ..found = const [
        AnilistMedia(id: 1, romajiTitle: 'Frieren', format: 'NOVEL'),
        AnilistMedia(id: 2, romajiTitle: 'Frieren', format: 'MANGA'),
      ]
      ..related = const [_sequel];
    await pump(tester, provider: 'mn:reader');
    expect(api.searched, [('Frieren', 'MANGA')]);
    // The novel of the same name comes first and is not what this reads.
    expect(api.relationsOf, [2]);
  });

  testWidgets('and a novel as the novel', (tester) async {
    api.found = const [
      AnilistMedia(id: 1, romajiTitle: 'Frieren', format: 'MANGA'),
      AnilistMedia(id: 2, romajiTitle: 'Frieren', format: 'NOVEL'),
    ];
    await pump(tester, provider: 'cat:anilist-novel');
    expect(api.relationsOf, [2]);
  });

  group('anime from the TMDB catalogue', () {
    setUp(() {
      tmdb.routes['/tmdb/tv/209867/recommendations'] = {
        'results': [
          {'id': 3, 'name': 'Something else'},
        ],
      };
    });

    testWidgets('gets its sequels from AniList', (tester) async {
      api
        ..found = const [AnilistMedia(id: 5, romajiTitle: 'Frieren')]
        ..related = const [_sequel];
      await pump(tester, provider: 'cat:tmdb', tmdbId: 209867, isAnime: true);
      expect(find.text('The Second Season'), findsOneWidget);
      expect(tmdb.asked, isEmpty);
    });

    testWidgets('and TMDB\'s own list when AniList does not have it', (
      tester,
    ) async {
      await pump(tester, provider: 'cat:tmdb', tmdbId: 209867, isAnime: true);
      expect(find.text('Something else'), findsOneWidget);
    });

    testWidgets('a page that cannot say is asked about, and a translated '
        'title is searched under its own name', (tester) async {
      tmdb.routes['/tmdb/tv/209867'] = {
        'name': 'Frieren',
        'original_language': 'ja',
        'genres': [
          {'id': 16, 'name': 'Animation'},
        ],
      };
      api
        ..found = const [AnilistMedia(id: 5, romajiTitle: 'Frieren')]
        ..related = const [_sequel];
      await pump(
        tester,
        provider: 'vidapi',
        title: 'Провожающая в последний путь',
        tmdbId: 209867,
      );
      expect(api.searched.last, ('Frieren', 'ANIME'));
      expect(find.text('The Second Season'), findsOneWidget);
    });
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('a two-line title keeps its format line at ${scale}x', (
      tester,
    ) async {
      api.related = const [
        AnilistRelation(
          id: 9,
          relationType: 'SEQUEL',
          title: 'A title long enough to need a second line on its card',
          format: 'TV_SHORT',
          year: 2024,
        ),
      ];
      await pump(
        tester,
        provider: 'cat:anilist',
        anilistId: 7,
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
      final meta = find.text('detail.format_tv_short · 2024');
      expect(meta, findsOneWidget);
      expect(
        tester.getBottomLeft(meta).dy,
        lessThanOrEqualTo(tester.getBottomLeft(find.byType(ListView)).dy),
      );
    });
  }

  test('AnilistApi.relations throws when it could not ask', () {
    final api = AnilistApi(dio: Dio()..httpClientAdapter = _Tmdb());
    expect(api.relations(1), throwsA(anything));
  });
}
