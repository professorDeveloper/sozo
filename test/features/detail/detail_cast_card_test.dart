import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:soplay/features/detail/domain/entities/cast_entity.dart';
import 'package:soplay/features/detail/presentation/pages/actor_page.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_cast_tab.dart';

/// What the cast grid hands the actor page.
///
/// No translations are loaded, so every `.tr()` renders as its own key — which
/// is what lets the "no role known" case be asserted by the presence of the
/// `detail.actor` label rather than by its current English wording.
void main() {
  late Object? pushedExtra;

  Future<void> pumpCast(
    WidgetTester tester,
    List<CastEntity> cast, {
    String? provider,
  }) async {
    pushedExtra = null;
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: DetailCastTab(cast: cast, provider: provider),
          ),
        ),
        GoRoute(
          path: '/actor',
          builder: (_, state) {
            pushedExtra = state.extra;
            return const Scaffold(body: Text('actor page'));
          },
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the character over the person, and looks up the person', (
    tester,
  ) async {
    await pumpCast(tester, const [
      CastEntity(
        id: 'Frieren',
        name: 'Tanezaki Atsumi',
        role: 'Frieren',
        searchName: 'Tanezaki Atsumi',
        image: 'f.png',
      ),
    ]);

    expect(find.text('Frieren'), findsOneWidget);
    expect(find.text('Tanezaki Atsumi'), findsOneWidget);
    // The word "Actor" stood where the person's name now stands.
    expect(find.text('detail.actor'), findsNothing);

    await tester.tap(find.text('Frieren'));
    await tester.pumpAndSettle();

    final args = pushedExtra;
    expect(args, isA<ActorArgs>());
    args as ActorArgs;
    // The search slug the actor page builds from this. It used to be the
    // joined "Frieren · Tanezaki Atsumi", which matched nothing.
    expect(args.name, 'Tanezaki Atsumi');
    expect(args.name, isNot(contains('·')));
    expect(args.role, 'Frieren');
    // The picture is the character's, so it is not sent as the person's.
    expect(args.image, isEmpty);
  });

  testWidgets('a cast entry with no character keeps the old single line', (
    tester,
  ) async {
    await pumpCast(tester, const [
      CastEntity(id: '1', name: 'Pedro Pascal', image: 'p.png'),
    ]);

    expect(find.text('Pedro Pascal'), findsOneWidget);
    expect(find.text('detail.actor'), findsOneWidget);

    await tester.tap(find.text('Pedro Pascal'));
    await tester.pumpAndSettle();

    final args = pushedExtra;
    expect(args, isA<ActorArgs>());
    args as ActorArgs;
    expect(args.name, 'Pedro Pascal');
    expect(args.role, isNull);
    expect(args.image, 'p.png');
  });

  testWidgets('the TMDB id and the source go along with the person', (
    tester,
  ) async {
    await pumpCast(tester, const [
      CastEntity(
        id: '1253360',
        name: 'Pedro Pascal',
        image: '',
        tmdbPersonId: 1253360,
      ),
    ], provider: 'cat:tmdb');
    await tester.tap(find.text('Pedro Pascal'));
    await tester.pumpAndSettle();
    final args = pushedExtra! as ActorArgs;
    expect(args.tmdbPersonId, 1253360);
    expect(args.provider, 'cat:tmdb');
  });

  testWidgets('a character nobody voices is called one and opens nothing', (
    tester,
  ) async {
    await pumpCast(tester, const [
      CastEntity(id: 'Guts', name: 'Guts', image: '', isCharacter: true),
    ]);
    expect(find.text('detail.character'), findsOneWidget);
    expect(find.text('detail.actor'), findsNothing);

    await tester.tap(find.text('Guts'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(pushedExtra, isNull);
    expect(find.text('actor page'), findsNothing);
  });
}
