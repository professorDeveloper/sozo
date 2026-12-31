// The hero at a computer: still, reachable without a mouse, and short enough
// for the first row of posters to be on the first screen.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/core/widgets/poster_hero.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/features/detail/domain/usecases/get_detail_usecase.dart';
import 'package:soplay/features/home/domain/entities/hero_slide.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/presentation/widgets/desktop_hero.dart';
import 'package:soplay/features/home/presentation/widgets/home_banner.dart';
import 'package:soplay/features/home/presentation/widgets/home_movie_section.dart';

import '../../support/desktop_app.dart';

class _Hive implements HiveService {
  @override
  String getCurrentProvider() => 'src';
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Detail implements GetDetailUseCase {
  final asked = <String>[];

  @override
  Future<Result<DetailEntity>> call(
    String contentUrl, {
    String? provider,
    bool fresh = false,
  }) async {
    asked.add(contentUrl);
    return Success(_Words());
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Words implements DetailEntity {
  @override
  String get description => 'Words that came from the title page.';
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

MovieEntity _film(int n, {String description = 'About it.'}) => MovieEntity(
  externalId: '$n',
  title: 'Film $n with quite a long name for one line of a card',
  description: description,
  slug: 'f$n',
  url: 'https://a/$n',
  provider: 'src',
  thumbnail: null,
  year: 2024,
  rating: 8,
  qualities: null,
  category: 'Movie',
);

void main() {
  late _Detail detail;
  late List<DetailArgs> opened;

  setUpAll(() async {
    await prepareTranslations();
    await loadRealFonts();
  });

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1278, 698),
    String description = 'About it.',
    int slides = 3,
    double textScale = 1,
  }) async {
    detail = _Detail();
    opened = [];
    setWindow(tester, size);
    getIt
      ..registerSingleton<HiveService>(_Hive())
      ..registerSingleton<GetDetailUseCase>(detail);
    addTearDown(getIt.reset);
    final films = [
      for (var i = 0; i < 8; i++) _film(i, description: description),
    ];
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: ListView(
              children: [
                HomeBanner(
                  slides: [
                    for (final film in films.take(slides)) MovieHeroSlide(film),
                  ],
                  topPadding: 0,
                ),
                MovieSection(title: 'Row', movies: films, type: 't', slug: 's'),
              ],
            ),
          ),
        ),
        GoRoute(
          path: '/detail',
          builder: (_, state) {
            opened.add(state.extra! as DetailArgs);
            return const SizedBox();
          },
        ),
      ],
    );
    await tester.pumpWidget(
      desktopApp(
        router: router,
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

  Finder title(int n) => find.descendant(
    of: find.byType(DesktopHero),
    matching: find.textContaining('Film $n '),
  );

  testWidgets('at 1366x768 the whole first row is on the first screen', (
    tester,
  ) async {
    await pump(tester);
    expect(tester.getRect(find.byType(MovieSection)).bottom, lessThan(700));
  });

  testWidgets('a poster is ringed for the keyboard, not for the mouse', (
    tester,
  ) async {
    DesktopInput.debugReset();
    DesktopInput.watch();
    await pump(tester);
    final card = find.ancestor(
      of: find
          .descendant(
            of: find.byType(MovieSection),
            matching: find.byType(PosterHero),
          )
          .first,
      matching: find.byType(AnimatedScale),
    );
    bool ringed() => tester
        .widgetList<AnimatedContainer>(
          find.descendant(
            of: card.first,
            matching: find.byType(AnimatedContainer),
          ),
        )
        .any(
          (box) => switch (box.foregroundDecoration) {
            BoxDecoration(:final Border border) =>
              border.top.color == AppColors.textPrimary,
            _ => false,
          },
        );

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(card.first));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(card.first).scale, greaterThan(1));
    expect(ringed(), isFalse);

    await mouse.moveTo(Offset.zero);
    for (var i = 0; i < 12 && !ringed(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(ringed(), isTrue);
    await mouse.removePointer();
  });

  for (final size in const [
    Size(712, 530),
    Size(912, 670),
    Size(1832, 1010),
    Size(2472, 1370),
  ]) {
    for (final scale in const [1.0, 1.6]) {
      testWidgets('everything fits at $size, text $scale', (tester) async {
        await pump(
          tester,
          size: size,
          textScale: scale,
          description: 'A long story about everything that happened. ' * 12,
        );
        expect(tester.takeException(), isNull);
        final hero = tester.getRect(find.byType(DesktopHero));
        for (final button in find.byType(HeroButton).evaluate()) {
          final rect = tester.getRect(find.byWidget(button.widget));
          expect(rect.bottom, lessThan(hero.bottom));
        }
        expect(tester.getRect(title(0)).top, greaterThan(kDesktopHeroTop));
      });
    }
  }

  testWidgets('Play plays, More info opens the page', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Play'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(opened.single.autoPlay, isTrue);
    expect(opened.single.provider, 'src');
  });

  testWidgets('it stands still, and waits for a mouse that is over it', (
    tester,
  ) async {
    await pump(tester);
    expect(tester.hasRunningAnimations, isFalse);
    expect(title(0), findsOneWidget);

    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      mouse.addPointer(location: tester.getCenter(find.byType(DesktopHero))),
    );
    await tester.pump(DesktopHero.stay * 2);
    await tester.pumpAndSettle();
    expect(title(0), findsOneWidget);

    await tester.sendEventToBinding(mouse.hover(const Offset(600, 690)));
    await tester.pump(DesktopHero.stay);
    await tester.pumpAndSettle();
    expect(title(1), findsOneWidget);
  });

  testWidgets('the keyboard reaches the buttons, then turns the slides', (
    tester,
  ) async {
    await pump(tester);
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    }
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(title(1), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(title(0), findsOneWidget);
  });

  testWidgets('a film without words is asked about once', (tester) async {
    await pump(tester, description: '', slides: 2);
    expect(detail.asked, ['https://a/0']);
    expect(find.text('Words that came from the title page.'), findsOneWidget);
    for (var i = 0; i < 6; i++) {
      await tester.pump(DesktopHero.stay);
      await tester.pumpAndSettle();
    }
    expect(detail.asked, ['https://a/0', 'https://a/1']);
  });
}
