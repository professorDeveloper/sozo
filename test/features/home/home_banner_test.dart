// The hero on Home: its buttons, its slides and its place in the page.
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/home/domain/entities/hero_slide.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/presentation/widgets/home_banner.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/usecases/add_favorite_usecase.dart';
import 'package:soplay/features/my_list/domain/usecases/remove_favorite_usecase.dart';

class _Hive implements HiveService {
  @override
  String getCurrentProvider() => 'src';
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _MyList
    implements
        MyListLocalDataSource,
        AddFavoriteUseCase,
        RemoveFavoriteUseCase {
  final saved = <String>{};

  @override
  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  @override
  bool isFavoriteByUrl(String contentUrl) => saved.contains(contentUrl);
  @override
  Future<Result<void>> call(Object what) async {
    what is FavoriteEntity ? saved.add(what.contentUrl) : saved.remove(what);
    revision.value++;
    return const Success(null);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _PrivateList implements PrivateListService {
  final urls = <String>{};

  @override
  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  @override
  bool contains(String contentUrl) => urls.contains(contentUrl);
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
  late _MyList myList;
  late _PrivateList private;

  setUp(() async {
    await getIt.reset();
    myList = _MyList();
    private = _PrivateList();
    getIt
      ..registerSingleton<HiveService>(_Hive())
      ..registerSingleton<MyListLocalDataSource>(myList)
      ..registerSingleton<PrivateListService>(private)
      ..registerSingleton<AddFavoriteUseCase>(myList)
      ..registerSingleton<RemoveFavoriteUseCase>(myList);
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
    ValueListenable<int>? count,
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
                      child: ValueListenableBuilder(
                        valueListenable: count ?? ValueNotifier(3),
                        builder: (_, count, _) => HomeBanner(
                          slides: [for (var i = 1; i <= count; i++) _slide(i)],
                          topPadding: 0,
                        ),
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
  bool isShown(WidgetTester tester, int n) {
    if (title(n).evaluate().isEmpty) return false;
    final middle = tester.getSize(find.byType(HomeBanner)).width / 2;
    return (tester.getCenter(title(n)).dx - middle).abs() < 40;
  }

  testWidgets('Play starts the film, the artwork only opens it', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(find.text('detail.play').hitTestable());
    await tester.pumpAndSettle();
    expect(opened.single.autoPlay, isTrue);
    expect(opened.single.contentUrl, 'https://a/1');
  });

  for (final direction in TextDirection.values) {
    testWidgets('its name, Play and dots share the middle line, '
        '${direction.name}', (tester) async {
      await show(tester, direction: direction);
      final middle = tester.getCenter(find.byType(HomeBanner)).dx;
      final play = find.ancestor(
        of: find.text('detail.play').hitTestable(),
        matching: find.bySubtype<TextButton>(),
      );
      expect(tester.getCenter(title(1)).dx, closeTo(middle, 1));
      expect(tester.getCenter(play).dx, closeTo(middle, 1));
      expect(
        tester.getRect(play).bottom,
        lessThan(tester.getRect(find.byType(HomeBanner)).bottom - 24),
        reason: 'the dots go under it',
      );
    });
  }

  testWidgets('a title is saved and taken off the list in place', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(find.byIcon(Icons.add_rounded).hitTestable());
    await tester.pump();
    expect(myList.saved, {'https://a/1'});
    await tester.tap(find.byIcon(Icons.check_rounded).hitTestable());
    await tester.pump();
    expect(myList.saved, isEmpty);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    expect(opened, isEmpty);
  });

  testWidgets('a title of the private list is not told apart as one', (
    tester,
  ) async {
    private.urls.add('https://a/1');
    await show(tester);
    expect(find.byIcon(Icons.lock_rounded), findsNothing);
    await tester.tap(find.byIcon(Icons.info_outline_rounded).hitTestable());
    await tester.pumpAndSettle();
    expect(opened.single.autoPlay, isFalse);
    expect(myList.saved, isEmpty);
  });

  testWidgets('the dots start over with the slides of another source', (
    tester,
  ) async {
    final count = ValueNotifier(3);
    addTearDown(count.dispose);
    await show(tester, count: count);
    int dot() => tester
        .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
        .toList()
        .indexWhere((d) => d.constraints!.maxWidth > 10);
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(isShown(tester, 2), isTrue);
    expect(dot(), 1);
    count.value = 0;
    await tester.pump();
    count.value = 3;
    await tester.pump(const Duration(milliseconds: 400));
    expect(isShown(tester, 1), isTrue);
    expect(dot(), 0);
  });

  testWidgets('passing to the next slide rebuilds no slide', (tester) async {
    await show(tester);
    await tester.pump();
    bool isSlide(Element e) =>
        '${e.widget.runtimeType}' == '_MovieSlideContent';
    final built = tester.allElements.where(isSlide).toSet();
    expect(built, isNotEmpty);
    final rebuilt = <Element>[];
    debugOnRebuildDirtyWidget = (element, _) {
      if (built.contains(element)) rebuilt.add(element);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
    await tester.pumpAndSettle();
    debugOnRebuildDirtyWidget = null;

    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 1);
    expect(rebuilt, isEmpty);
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
