// "What do we watch tonight?" from the first frame to a playing title.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/localization/borrowed_localizations.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/core/system/whats_new.dart';
import 'package:soplay/core/widgets/app_chip.dart';
import 'package:soplay/core/widgets/capsule_button.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_bloc.dart';
import 'package:soplay/features/tonight/domain/tonight_mood.dart';
import 'package:soplay/features/tonight/presentation/pages/tonight_page.dart';
import 'package:soplay/features/tonight/presentation/widgets/tonight_art.dart';

import 'tonight_support.dart';

class _Translations extends AssetLoader {
  const _Translations();
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      jsonDecode(
            File(
              'assets/translations/${locale.languageCode}.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
}

const _watch = ValueKey('tonight.watch');
const _again = ValueKey('tonight.again');

void main() {
  late TonightWorld world;
  late List<DetailArgs> opened;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  setUp(() async {
    world = await TonightWorld.open();
    opened = [];
  });
  tearDown(TonightWorld.close);

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    String language = 'en',
    double textScale = 1,
    bool still = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bloc = await world.homeBloc();
    addTearDown(bloc.close);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const TonightPage()),
        GoRoute(
          path: '/detail',
          builder: (_, state) {
            opened.add(state.extra! as DetailArgs);
            return const Scaffold(body: Text('detail page'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: [Locale(language)],
        startLocale: Locale(language),
        path: 'assets/translations',
        assetLoader: const _Translations(),
        saveLocale: false,
        child: Builder(
          builder: (context) => BlocProvider<HomeBloc>.value(
            value: bloc,
            child: MaterialApp.router(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: [
                ...kBorrowedLocalizationsDelegates,
                ...context.localizationDelegates,
              ],
              routerConfig: router,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(textScale),
                  disableAnimations: still,
                ),
                child: child!,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  /// The title named on the page.
  String shown(WidgetTester tester, Iterable<String> among) {
    final found = among.where((t) => find.text(t).evaluate().isNotEmpty);
    return found.join(', ');
  }

  Future<void> another(WidgetTester tester) async {
    await tester.tap(find.text('Another one'));
    await settle(tester);
  }

  void homeHas(
    Map<String, List<MovieEntity>> rails, {
    List<String> genres = const [],
  }) {
    world.home
      ..home = homeOf(rails)
      ..genres = [for (final slug in genres) genre(slug)];
  }

  testWidgets('the first title is there before anything is asked', (
    tester,
  ) async {
    world.offline = true;
    await world.save('Heat', daysAgo: 45);
    await open(tester);
    expect(find.text('Heat'), findsOneWidget);

    await settle(tester);
    expect(find.text('Heat'), findsOneWidget);
    expect(find.text('In your list since November'), findsOneWidget);
    expect(
      find.text('No internet. Only downloaded titles will play now.'),
      findsOneWidget,
    );
    expect(world.home.asked, isEmpty);
    expect(world.detail.asked, isEmpty);
  });

  testWidgets('opening it is what makes it no longer new', (tester) async {
    await Hive.box(
      AppConstants.settingsBox,
    ).put(AppConstants.whatsNewVersionKey, '3.2.1');
    expect(WhatsNew.isNew('tonight'), isTrue);
    await open(tester);
    expect(WhatsNew.isNew('tonight'), isFalse);
  });

  testWidgets('Another one says no, and going back takes it back', (
    tester,
  ) async {
    await world.save('Heat');
    await world.save('Ronin');
    await open(tester);
    await settle(tester);
    final first = shown(tester, ['Heat', 'Ronin']);
    final second = first == 'Heat' ? 'Ronin' : 'Heat';

    await another(tester);
    expect(shown(tester, ['Heat', 'Ronin']), second);
    expect(world.store.passed.keys, [first.toLowerCase()]);

    await tester.tap(find.byTooltip('Back to the previous one'));
    await settle(tester);
    expect(shown(tester, ['Heat', 'Ronin']), first);
    expect(world.store.passed, isEmpty);
  });

  testWidgets('a swipe over the words turns the page too', (tester) async {
    await world.save('Heat');
    await world.save('Ronin');
    await open(tester);
    await settle(tester);
    final first = shown(tester, ['Heat', 'Ronin']);
    await tester.fling(
      find.text(first),
      const Offset(-300, 0),
      1200,
      warnIfMissed: false,
    );
    await settle(tester);
    expect(shown(tester, ['Heat', 'Ronin']), isNot(first));
    expect(world.store.passed, hasLength(1));
  });

  testWidgets('the next artwork is fetched ahead', (tester) async {
    for (final title in ['A', 'B', 'C', 'D']) {
      await world.save(title);
    }
    await open(tester);
    await settle(tester);
    final built = tester.widgetList<TonightArt>(
      find.byType(TonightArt, skipOffstage: false),
    );
    expect([for (final art in built) art.index], containsAll([0, 1]));
  });

  testWidgets('Watch opens the title and starts it', (tester) async {
    await world.save('Heat');
    await open(tester);
    await settle(tester);
    await tester.tap(find.byKey(_watch));
    await settle(tester);
    expect(find.text('detail page'), findsOneWidget);
    expect(opened.single.contentUrl, urlOf('Heat'));
    expect(opened.single.provider, 'src');
    expect(opened.single.autoPlay, isTrue);
    expect(opened.single.startFromHistory, isFalse);
  });

  testWidgets('a series goes on where it was left', (tester) async {
    await world.watch('Lost', episode: 5);
    await open(tester);
    await settle(tester);
    expect(find.text('You stopped at EP 5'), findsOneWidget);
    await tester.tap(find.byKey(_watch));
    await settle(tester);
    expect(opened.single.resumeEpisodeIndex, 4);
    expect(opened.single.startFromHistory, isTrue);
  });

  testWidgets('a tap on the artwork only opens the title', (tester) async {
    await world.save('Heat');
    await open(tester);
    await settle(tester);
    await tester.tapAt(const Offset(195, 300));
    await settle(tester);
    expect(opened.single.autoPlay, isFalse);
  });

  testWidgets('a title is saved from here, and taken off again', (
    tester,
  ) async {
    homeHas({
      'Popular': [movie('Alien', rating: 8.5, year: 1979)],
    });
    await open(tester);
    await settle(tester);
    expect(find.text('1979  ·  8.5/10'), findsOneWidget);
    expect(find.text('From “Popular”'), findsOneWidget);

    await tester.tap(find.byTooltip('Add to My List'));
    await settle(tester);
    expect(world.myList.getAll().single.title, 'Alien');
    expect(find.text('Alien'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove from My List'));
    await settle(tester);
    expect(world.myList.getAll(), isEmpty);
  });

  testWidgets('it runs out, says so, and starts over', (tester) async {
    await world.save('Heat');
    await open(tester);
    await settle(tester);
    await another(tester);
    expect(find.text("That's all for tonight"), findsOneWidget);
    expect(find.byKey(_watch), findsNothing);

    await tester.tap(find.byKey(_again));
    await settle(tester);
    expect(find.text('Heat'), findsOneWidget);
    expect(find.byKey(_watch), findsOneWidget);
  });

  testWidgets(
    'a title passed does not come back when the page is opened again',
    (tester) async {
      await world.save('Heat');
      await world.store.pass('heat');
      await open(tester);
      await settle(tester);
      expect(find.text('Heat'), findsNothing);
      expect(find.text("That's all for tonight"), findsOneWidget);
    },
  );

  testWidgets('with nothing at all it says what to do', (tester) async {
    await open(tester);
    await settle(tester);
    expect(find.text('Nothing to suggest yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('the questions', () {
    testWidgets('offer only what the source has', (tester) async {
      homeHas(
        {
          'Popular': [movie('Alien')],
        },
        genres: ['komediya', 'ujas', 'sport'],
      );
      await open(tester);
      await settle(tester);
      expect(
        [
          for (final c in tester.widgetList<AppChip>(find.byType(AppChip)))
            c.label,
        ],
        ['Funny', 'Scary'],
      );
    });

    testWidgets('a mood brings its titles, and is remembered', (tester) async {
      homeHas(
        {
          'Popular': [movie('Alien')],
        },
        genres: ['comedy', 'horror'],
      );
      await world.save('Heat');
      world.home.genrePages['comedy'] = [movie('Up', rating: 8.2)];
      world.home.genrePages['horror'] = [];
      await open(tester);
      await settle(tester);
      expect(find.text('Heat'), findsOneWidget);

      final gate = world.home.gate = Completer<void>();
      world.home.genrePages['comedy'] = [movie('Up', rating: 8.2)];
      await tester.tap(find.text('Funny'));
      await settle(tester);
      expect(world.store.mood, TonightMood.funny);
      gate.complete();
      await settle(tester);
      expect(find.text('Up'), findsOneWidget);
      expect(find.text('Comedy, highly rated'), findsOneWidget);

      await tester.tap(find.text('Funny'));
      await settle(tester);
      expect(world.store.mood, isNull);
      expect(find.text('Heat'), findsOneWidget);
    });

    testWidgets('while the source is asked, their own titles and why', (
      tester,
    ) async {
      homeHas({}, genres: ['comedy']);
      await world.store.setMood(TonightMood.funny);
      await world.save('Heat');
      world.home.genrePages['comedy'] = [movie('Up')];
      final gate = world.home.gate = Completer<void>();
      await open(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Heat'), findsOneWidget);
      expect(
        find.text('Asking SRC. Meanwhile, titles you already have.'),
        findsOneWidget,
      );

      gate.complete();
      await settle(tester);
      expect(find.text('Up'), findsOneWidget);
      expect(find.text('Heat'), findsNothing);
    });

    testWidgets('a source that does not answer is said to', (tester) async {
      homeHas({}, genres: ['comedy']);
      await world.store.setMood(TonightMood.funny);
      await world.save('Heat');
      await open(tester);
      await settle(tester);
      expect(find.text('Heat'), findsOneWidget);
      expect(find.textContaining('SRC is not answering'), findsOneWidget);
    });

    testWidgets('film or series', (tester) async {
      homeHas({
        'Popular': [
          movie('A film', category: 'movie', rating: 9),
          movie('A series', category: 'tv', rating: 5),
        ],
      });
      await open(tester);
      await settle(tester);
      expect(find.text('A film'), findsOneWidget);
      await tester.tap(find.widgetWithText(AppChip, 'TV'));
      await settle(tester);
      expect(find.text('A series'), findsOneWidget);
    });

    testWidgets('are not put to a child', (tester) async {
      ProfileScope.set(kids: true);
      homeHas(
        {
          'Popular': [movie('Alien')],
        },
        genres: ['horror', 'family'],
      );
      world.home.genrePages['family'] = [movie('Up')];
      world.home.genrePages['horror'] = [movie('Saw')];
      await open(tester);
      await settle(tester);
      expect(find.byType(AppChip), findsNothing);
      expect(find.text('Up'), findsOneWidget);
      expect(world.home.asked.any((a) => a.contains('horror')), isFalse);
    });
  });

  testWidgets('what arrives joins behind the title on screen', (tester) async {
    await world.save('Heat');
    homeHas({}, genres: ['drama']);
    final gate = world.home.gate = Completer<void>();
    world.home.genrePages['drama'] = [movie('Up', rating: 9.5)];
    await open(tester);
    await settle(tester);
    expect(find.text('Heat'), findsOneWidget);
    gate.complete();
    await settle(tester);
    expect(find.text('Heat'), findsOneWidget);
    await another(tester);
    expect(find.text('Up'), findsOneWidget);
  });

  testWidgets('a title made private leaves the page', (tester) async {
    await world.save('Heat');
    await world.save('Ronin');
    await open(tester);
    await settle(tester);
    final first = shown(tester, ['Heat', 'Ronin']);
    await world.private.add(favorite(first));
    await settle(tester);
    expect(find.text(first), findsNothing);
    expect(shown(tester, ['Heat', 'Ronin']), isNotEmpty);
  });

  testWidgets('without animations nothing slides', (tester) async {
    await world.save('Heat');
    await world.save('Ronin');
    await open(tester, still: true);
    await settle(tester);
    final first = shown(tester, ['Heat', 'Ronin']);
    await tester.tap(find.text('Another one'));
    await tester.pump();
    await tester.pump();
    expect(shown(tester, ['Heat', 'Ronin']), isNot(first));
  });

  group('fits', () {
    for (final (name, size, scale, language) in const [
      ('a narrow phone', Size(320, 568), 1.0, 'en'),
      ('a narrow phone, large text', Size(320, 568), 1.6, 'ru'),
      ('a phone, large text', Size(390, 844), 1.6, 'uz'),
      ('a phone on its side, large text', Size(667, 375), 1.6, 'de'),
      ('a tablet', Size(1024, 1366), 1.0, 'en'),
      ('a tablet on its side, large text', Size(1024, 768), 1.6, 'fr'),
      ('right to left', Size(360, 740), 1.6, 'ar'),
      ('a television', Size(960, 540), 1.0, 'tr'),
    ]) {
      testWidgets(name, (tester) async {
        homeHas(
          {
            'Popular': [
              movie(
                'A film with a rather long name that goes on',
                category: 'movie',
                rating: 8.1,
                year: 1999,
              ),
              movie('Series', category: 'tv'),
            ],
          },
          genres: ['comedy', 'horror', 'drama', 'action', 'family'],
        );
        await world.save(
          'Another film whose name takes more than a line',
          daysAgo: 500,
        );
        await open(tester, size: size, textScale: scale, language: language);
        await settle(tester);
        expect(tester.takeException(), isNull);

        final bounds = Offset.zero & size;
        for (final button in [
          ...find.byType(CapsuleButton).evaluate(),
          ...find.byType(RoundIconButton).evaluate(),
        ]) {
          final box = button.renderObject! as RenderBox;
          final rect = box.localToGlobal(Offset.zero) & box.size;
          expect(bounds.contains(rect.topLeft), isTrue, reason: '$rect');
          expect(bounds.contains(rect.bottomRight), isTrue, reason: '$rect');
          expect(rect.height, greaterThanOrEqualTo(44));
        }

        for (var i = 0; i < 3; i++) {
          await tester.tap(find.byType(CapsuleButton).last);
          await settle(tester);
          expect(tester.takeException(), isNull);
        }
      });
    }
  });

  testWidgets('right to left, the next one comes from the other side', (
    tester,
  ) async {
    await world.save('Heat');
    await world.save('Ronin');
    await open(tester, language: 'ar');
    await settle(tester);
    final first = shown(tester, ['Heat', 'Ronin']);
    final watch = tester.getCenter(find.byKey(_watch));
    expect(
      tester.getCenter(find.byType(RoundIconButton).first).dx,
      lessThan(watch.dx),
    );
    await tester.fling(
      find.text(first),
      const Offset(300, 0),
      1200,
      warnIfMissed: false,
    );
    await settle(tester);
    expect(shown(tester, ['Heat', 'Ronin']), isNot(first));
  });

  group('with a remote', () {
    String focused(WidgetTester tester) {
      final context = FocusManager.instance.primaryFocus!.context!;
      String? label;
      context.visitAncestorElements((element) {
        label = switch (element.widget) {
          CapsuleButton(:final label) => label,
          RoundIconButton(:final label) => label,
          AppChip(:final label) => label,
          _ => null,
        };
        return label == null;
      });
      return label ?? '$context';
    }

    Future<String> press(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await settle(tester);
      return focused(tester);
    }

    testWidgets(
      'Watch has the focus and the rest is a step away',
      (tester) async {
        homeHas(
          {
            'Popular': [movie('Alien'), movie('Up')],
          },
          genres: ['comedy'],
        );
        await world.save('Heat');
        await open(tester);
        await settle(tester);

        expect(focused(tester), 'Play');
        expect(
          await press(tester, LogicalKeyboardKey.arrowRight),
          'Remove from My List',
        );
        expect(await press(tester, LogicalKeyboardKey.arrowLeft), 'Play');
        expect(
          await press(tester, LogicalKeyboardKey.arrowDown),
          'Another one',
        );
        await press(tester, LogicalKeyboardKey.enter);
        expect(world.store.passed.keys, ['heat']);
        expect(focused(tester), 'Another one', reason: 'the focus stays put');
        expect(
          await press(tester, LogicalKeyboardKey.arrowRight),
          'Back to the previous one',
        );
        await press(tester, LogicalKeyboardKey.arrowLeft);
        await press(tester, LogicalKeyboardKey.arrowUp);
        expect(focused(tester), 'Play');
        expect(await press(tester, LogicalKeyboardKey.arrowUp), 'Funny');
      },
      variant: TargetPlatformVariant.desktop(),
    );

    testWidgets(
      'on a wide screen they stand in one line',
      (tester) async {
        await world.save('Heat');
        await world.save('Ronin');
        await open(tester, size: const Size(1280, 720));
        await settle(tester);
        expect(focused(tester), 'Play');
        expect(
          await press(tester, LogicalKeyboardKey.arrowRight),
          'Another one',
        );
        await press(tester, LogicalKeyboardKey.enter);
        expect(
          await press(tester, LogicalKeyboardKey.arrowRight),
          'Back to the previous one',
        );
        expect(
          await press(tester, LogicalKeyboardKey.arrowRight),
          'Remove from My List',
        );
      },
      variant: TargetPlatformVariant.desktop(),
    );
  });
}
