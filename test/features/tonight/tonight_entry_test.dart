// The way in from Home and Search: there only when it leads somewhere.
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/localization/borrowed_localizations.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_bloc.dart';
import 'package:soplay/features/tonight/data/tonight_pool.dart';
import 'package:soplay/features/tonight/presentation/widgets/tonight_entry.dart';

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

const _title = 'What do we watch tonight?';

void main() {
  late TonightWorld world;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });
  setUp(() async => world = await TonightWorld.open());
  tearDown(TonightWorld.close);

  Future<void> show(
    WidgetTester tester, {
    double width = 390,
    double textScale = 1,
    String language = 'en',
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bloc = await world.homeBloc();
    addTearDown(bloc.close);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: Column(
              children: const [
                TonightEntry(padding: EdgeInsets.fromLTRB(16, 20, 16, 4)),
              ],
            ),
          ),
        ),
        GoRoute(
          path: '/tonight',
          builder: (_, _) => const Scaffold(body: Text('tonight page')),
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
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// What the entry waits before it looks again.
  Future<void> later(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  void nothing(WidgetTester tester) {
    expect(find.text(_title), findsNothing);
    expect(tester.getSize(find.byType(TonightEntry)).height, 0);
  }

  testWidgets('nothing to suggest, nothing on the page', (tester) async {
    await show(tester);
    nothing(tester);
  });

  testWidgets('a private title gives nothing away', (tester) async {
    await world.private.add(favorite('Secret'));
    await show(tester);
    nothing(tester);
  });

  testWidgets('only finished titles are nothing to suggest', (tester) async {
    await world.save('Heat');
    await world.watch('Heat', progress: 1);
    await show(tester);
    nothing(tester);
  });

  testWidgets('it is not for a page of books', (tester) async {
    await world.save('Heat');
    world.hive.mode = 'manga';
    await show(tester);
    nothing(tester);
  });

  testWidgets('an app without the picker does without it', (tester) async {
    await world.save('Heat');
    await getIt.unregister<TonightPool>();
    await show(tester);
    nothing(tester);
  });

  testWidgets('a saved title is enough, without a Home', (tester) async {
    await world.save('Heat');
    await show(tester);
    expect(find.text(_title), findsOneWidget);
  });

  testWidgets('so are the rows of Home', (tester) async {
    world.home.home = homeOf({
      'Popular': [movie('Heat')],
    });
    await show(tester);
    expect(find.text(_title), findsOneWidget);
  });

  testWidgets('it follows My List', (tester) async {
    await show(tester);
    nothing(tester);

    await world.save('Heat');
    await later(tester);
    expect(find.text(_title), findsOneWidget);

    await world.myList.removeByUrl(urlOf('Heat'));
    await later(tester);
    nothing(tester);
  });

  testWidgets('it opens the page, and is one button to a reader', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await world.save('Heat');
    await show(tester);
    expect(
      tester.getSemantics(find.text(_title)),
      isSemantics(isButton: true, hasTapAction: true),
    );
    expect(
      tester.getSize(find.byType(TonightEntry)).height,
      greaterThanOrEqualTo(44),
    );

    await tester.tap(find.text(_title));
    await tester.pumpAndSettle();
    expect(find.text('tonight page'), findsOneWidget);
    handle.dispose();
  });

  for (final (language, width, scale) in const [
    ('ru', 320.0, 1.6),
    ('de', 320.0, 1.6),
    ('ar', 320.0, 1.6),
    ('uz', 390.0, 1.6),
    ('en', 1024.0, 1.0),
  ]) {
    testWidgets('it fits: $language, $width wide, text x$scale', (
      tester,
    ) async {
      for (final title in ['Heat', 'Up', 'Alien']) {
        await world.save(title);
      }
      await show(tester, width: width, textScale: scale, language: language);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(TonightEntry)).height, greaterThan(44));
    });
  }
}
