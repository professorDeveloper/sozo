import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/detail/data/actor_data_source.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/detail/presentation/pages/actor_page.dart';

/// Answers each path from [routes]; anything else is a 501.
class _Backend implements HttpClientAdapter {
  final Map<String, Object> routes = {};
  final asked = <Uri>[];
  bool down = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    asked.add(options.uri);
    final page = options.uri.queryParameters['page'];
    final body =
        routes['${options.uri.path}?$page'] ?? routes[options.uri.path];
    final status = down ? 503 : (body == null ? 501 : 200);
    return ResponseBody.fromString(
      jsonEncode(status == 200 ? body : {'message': 'Unsupported operation'}),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Hive implements HiveService {
  @override
  String getCurrentProvider() => 'cat:tmdb';
  @override
  bool get showAdultContent => false;
  @override
  String get dateFormatPattern => '';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _credit(
  int id,
  String title, {
  num popularity = 1,
  String type = 'movie',
  String character = 'Someone',
  bool adult = false,
}) => {
  'id': id,
  'media_type': type,
  type == 'tv' ? 'name' : 'title': title,
  'popularity': popularity,
  'character': character,
  'adult': adult,
};

Map<String, dynamic> _person(List<Map<String, dynamic>> cast) => {
  'id': 1253360,
  'name': 'Pedro Pascal',
  'birthday': '1975-04-02',
  'place_of_birth': 'Santiago, Chile',
  'biography': 'An actor.',
  'also_known_as': ['Педро Паскаль'],
  'combined_credits': {'cast': cast},
  'translations': {
    'translations': [
      {
        'iso_639_1': 'uz',
        'iso_3166_1': 'UZ',
        'data': {'biography': 'Aktyor.'},
      },
    ],
  },
};

void main() {
  late _Backend backend;
  late Object? opened;

  setUp(() {
    backend = _Backend();
    opened = null;
    getIt
      ..registerSingleton<HiveService>(_Hive())
      ..registerSingleton<Dio>(
        Dio(BaseOptions(baseUrl: 'https://api.test'))
          ..httpClientAdapter = backend,
      );
  });
  tearDown(() async => getIt.reset());

  List<String> paths() => [for (final u in backend.asked) u.path];

  Future<void> pump(
    WidgetTester tester,
    ActorArgs args, {
    double textScale = 1,
  }) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => ActorPage(args: args),
        ),
        GoRoute(
          path: '/detail',
          builder: (_, state) {
            opened = state.extra;
            return const Scaffold(body: Text('detail page'));
          },
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a TMDB title: the person by id, each title once, best known '
      'first', (tester) async {
    backend.routes['/tmdb/person/1253360'] = _person([
      _credit(9, 'A talk show', type: 'tv', popularity: 900, character: 'Self'),
      _credit(1, 'Small film', popularity: 2),
      _credit(2, 'Big series', type: 'tv', popularity: 80),
      _credit(2, 'Big series', type: 'tv', popularity: 80),
      _credit(3, 'Adult film', popularity: 70, adult: true),
    ]);
    await pump(
      tester,
      const ActorArgs(
        name: 'Pedro Pascal',
        provider: 'cat:tmdb',
        tmdbPersonId: 1253360,
      ),
    );

    expect(paths(), ['/tmdb/person/1253360']);
    expect(find.text('Big series'), findsOneWidget);
    expect(find.text('Adult film'), findsNothing);
    expect(find.text('(3)'), findsOneWidget);
    final x = [
      for (final t in ['Big series', 'Small film', 'A talk show'])
        tester.getTopLeft(find.text(t)).dx,
    ];
    expect(x, [...x]..sort());

    await tester.ensureVisible(find.text('Big series'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Big series'));
    await tester.pumpAndSettle();
    final args = opened! as DetailArgs;
    expect(args.contentUrl, 'https://www.themoviedb.org/tv/2');
    expect(args.provider, 'cat:tmdb');
  });

  testWidgets('the way back has a name and a full-size target', (tester) async {
    final semantics = tester.ensureSemantics();
    backend.routes['/tmdb/person/1'] = _person([_credit(1, 'Film')]);
    await pump(
      tester,
      const ActorArgs(
        name: 'Pedro Pascal',
        provider: 'cat:tmdb',
        tmdbPersonId: 1,
      ),
    );
    final back = find.bySemanticsLabel('general.back');
    expect(back, findsOneWidget);
    expect(tester.getSize(back).shortestSide, greaterThanOrEqualTo(44));
    semantics.dispose();
  });

  testWidgets('says who they are, a few lines at a time', (tester) async {
    backend.routes['/tmdb/person/1'] = _person([_credit(1, 'Film')])
      ..['biography'] = 'A long life in pictures. ' * 40;
    await pump(
      tester,
      const ActorArgs(
        name: 'Pedro Pascal',
        provider: 'cat:tmdb',
        tmdbPersonId: 1,
      ),
    );

    expect(find.textContaining('Santiago, Chile'), findsOneWidget);
    final folded = tester.getSize(find.textContaining('A long life')).height;
    await tester.tap(find.text('detail.show_more'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.textContaining('A long life')).height,
      greaterThan(folded),
    );
    expect(find.text('detail.show_less'), findsOneWidget);
  });

  testWidgets('an extension source is never asked for a person', (
    tester,
  ) async {
    backend.routes['/tmdb/search/person'] = {
      'results': [
        {'id': 5, 'name': 'Pedro Pascual', 'popularity': 90},
        {'id': 1253360, 'name': 'Pedro Pascal', 'popularity': 50},
      ],
    };
    backend.routes['/tmdb/person/1253360'] = _person([_credit(1, 'Film')]);
    await pump(
      tester,
      const ActorArgs(name: 'Pedro Pascal', provider: 'cs:Something'),
    );

    expect(paths(), ['/tmdb/search/person', '/tmdb/person/1253360']);
    expect(find.text('Film'), findsOneWidget);
  });

  testWidgets('a server source answers for itself, page by page, and repeats '
      'are dropped', (tester) async {
    Map<String, dynamic> page(int n, List<int> ids) => {
      'provider': 'idub',
      'page': n,
      'totalPages': 3,
      'items': [
        for (final id in ids)
          {'title': 'T$id', 'contentUrl': 'https://idub.test/$id'},
      ],
    };
    backend.routes
      ..['/contents/actor/Pedro%20Pascal?1'] = page(1, [
        for (var i = 1; i <= 20; i++) i,
      ])
      ..['/contents/actor/Pedro%20Pascal?2'] = page(2, [19, 20])
      ..['/contents/actor/Pedro%20Pascal?3'] = page(3, [20, 21]);
    await pump(tester, const ActorArgs(name: 'Pedro Pascal', provider: 'idub'));

    expect(backend.asked.single.queryParameters['provider'], 'idub');
    expect(find.text('(20)'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -6000));
    await tester.pumpAndSettle();
    expect(backend.asked, hasLength(3));
    expect(find.text('T21'), findsOneWidget);
    expect(find.text('T20'), findsOneWidget);

    await tester.ensureVisible(find.text('T21'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('T21'));
    await tester.pumpAndSettle();
    // The list names no source for the title, so the one that was asked is it.
    expect((opened! as DetailArgs).provider, 'idub');
  });

  testWidgets('a source that knows no people leaves it to TMDB', (
    tester,
  ) async {
    backend.routes['/tmdb/person/1253360'] = _person([_credit(1, 'Film')]);
    await pump(
      tester,
      const ActorArgs(
        name: 'Pedro Pascal',
        provider: 'kisskh',
        tmdbPersonId: 1253360,
      ),
    );
    expect(find.text('Film'), findsOneWidget);
  });

  testWidgets('a failure is said in words, and Retry asks again', (
    tester,
  ) async {
    backend
      ..routes['/tmdb/person/1253360'] = _person([_credit(1, 'Film')])
      ..down = true;
    await pump(
      tester,
      const ActorArgs(
        name: 'Pedro Pascal',
        provider: 'cat:tmdb',
        tmdbPersonId: 1253360,
      ),
    );
    expect(find.text('detail.actor_failed'), findsOneWidget);
    expect(find.textContaining('Unsupported'), findsNothing);

    backend.down = false;
    await tester.tap(find.text('general.retry'));
    await tester.pumpAndSettle();
    expect(find.text('Film'), findsOneWidget);
    expect(find.text('detail.actor_failed'), findsNothing);
  });

  testWidgets('nobody by that name is an answer, not a failure', (
    tester,
  ) async {
    backend.routes['/tmdb/search/person'] = {'results': <Object>[]};
    await pump(
      tester,
      const ActorArgs(name: 'Nobody Known', provider: 'cat:anilist'),
    );
    expect(find.text('detail.no_films'), findsOneWidget);
    expect(find.text('general.retry'), findsNothing);
  });

  testWidgets('a long name at twice the text size fits', (tester) async {
    backend.routes['/tmdb/person/1'] = _person([_credit(1, 'Film')]);
    await pump(
      tester,
      const ActorArgs(
        name: 'Somebody With A Remarkably Long Name Indeed',
        provider: 'cat:tmdb',
        tmdbPersonId: 1,
      ),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    final name = tester.getRect(
      find.text('Somebody With A Remarkably Long Name Indeed').first,
    );
    expect(
      tester.getRect(find.text('detail.actor')).top,
      greaterThanOrEqualTo(name.bottom),
    );
  });

  group('the person behind a name', () {
    ActorDataSource source({String language = 'en'}) =>
        ActorDataSource(getIt<Dio>(), language: language);

    test('AniList writes the family name first', () async {
      backend.routes['/tmdb/search/person'] = {
        'results': [
          {'id': 1, 'name': 'Atsumi Tanezaki', 'popularity': 3},
        ],
      };
      backend.routes['/tmdb/person/1'] = _person([]);
      expect(await source().byName('Tanezaki Atsumi'), isNotNull);
    });

    test('a name in another script is checked against their aliases', () async {
      backend.routes['/tmdb/search/person'] = {
        'results': [
          {'id': 1, 'name': 'Pedro Pascal'},
        ],
      };
      backend.routes['/tmdb/person/1'] = _person([]);
      expect(await source().byName('Педро Паскаль'), isNotNull);
      expect(await source().byName('Педро Альмодовар'), isNull);
    });

    test('the biography comes in the viewer\'s language when there is one, '
        'and in English otherwise', () async {
      backend.routes['/tmdb/person/1'] = _person([]);
      expect((await source(language: 'uz').byId(1)).biography, 'Aktyor.');
      expect((await source(language: 'ru').byId(1)).biography, 'An actor.');
    });
  });
}
