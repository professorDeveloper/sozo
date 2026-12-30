// The hero on Home: its buttons, its slides and its place in the page.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/home/domain/entities/hero_slide.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/presentation/widgets/home_banner.dart';

class _Hive implements HiveService {
  @override
  String getCurrentProvider() => 'src';
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

HeroSlide _slide(int n) => MovieHeroSlide(
  MovieEntity(
    externalId: '$n',
    title: 'Film $n with a name too long for one line of a phone',
    description: 'What it is about, told at some length.',
    slug: 'film-$n',
    url: 'https://a/$n',
    provider: 'src',
    thumbnail: null,
    year: 2024,
    rating: 8,
    qualities: null,
    category: 'Movie',
  ),
);

void main() {
  late List<DetailArgs> opened;

  setUp(() async {
    await getIt.reset();
    getIt.registerSingleton<HiveService>(_Hive());
    opened = [];
    debugPhoneLayout = true;
  });
  tearDown(() async {
    debugPhoneLayout = false;
    await getIt.reset();
  });

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1,
    TextDirection direction = TextDirection.ltr,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: Directionality(
              textDirection: direction,
              child: Scaffold(
                body: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: HomeBanner(
                        slides: [for (var i = 1; i < 4; i++) _slide(i)],
                        topPadding: 0,
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 2000)),
                  ],
                ),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/detail',
          builder: (_, state) {
            opened.add(state.extra! as DetailArgs);
            return const Scaffold();
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump(const Duration(milliseconds: 500));
  }

  Finder title(int n) => find.textContaining('Film $n with');
  bool isShown(WidgetTester tester, int n) =>
      title(n).evaluate().isNotEmpty &&
      tester.getTopLeft(title(n)).dx.abs() < 40;

  testWidgets('Play starts the film, the artwork only opens it', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(find.text('detail.play').hitTestable());
    await tester.pumpAndSettle();
    expect(opened.single.autoPlay, isTrue);
    expect(opened.single.contentUrl, 'https://a/1');
  });

  testWidgets('a slide does not leave under a finger', (tester) async {
    await show(tester);
    await tester.pump(const Duration(seconds: 6));
    final finger = await tester.startGesture(const Offset(200, 200));
    await tester.pump(const Duration(seconds: 9));
    expect(isShown(tester, 1), isTrue);
    await finger.cancel();
    await tester.pump(const Duration(seconds: 6));
    expect(isShown(tester, 1), isTrue, reason: 'counted afresh');
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(isShown(tester, 2), isTrue);
  });

  testWidgets('and stands still when the page is past it', (tester) async {
    await show(tester);
    await tester.drag(
      find.byType(CustomScrollView),
      const Offset(0, -400),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 9));
    await tester.pump(const Duration(seconds: 1));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 420));
    await tester.pump(const Duration(seconds: 1));
    expect(isShown(tester, 1), isTrue);
  });

  for (final (name, size, scale) in [
    ('a small phone', const Size(320, 568), 1.0),
    ('very large text', const Size(360, 700), 2.0),
    ('a phone on its side', const Size(844, 390), 1.0),
  ]) {
    for (final direction in TextDirection.values) {
      testWidgets('its words stay inside on $name, ${direction.name}', (
        tester,
      ) async {
        await show(tester, size: size, textScale: scale, direction: direction);
        expect(tester.takeException(), isNull);
        final hero = tester.getRect(find.byType(HomeBanner));
        expect(tester.getRect(title(1)).top, greaterThan(hero.top + 8));
        expect(
          tester.getRect(find.text('detail.play').first).bottom,
          lessThan(hero.bottom),
        );
      });
    }
  }
}
