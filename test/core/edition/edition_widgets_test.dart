// The two screens a person meets when something is not in this edition.
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/edition/unavailable_page.dart';
import 'package:soplay/core/navigation/nav_controller.dart';
import 'package:soplay/core/widgets/app_buttons.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/features/detail/presentation/widgets/not_here_card.dart';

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

DetailEntity _title(String provider) => DetailEntity(
  provider: provider,
  contentId: '1',
  contentUrl: 'https://x.test/1',
  title: 't',
  description: '',
  thumbnail: '',
  year: 2020,
  duration: null,
  country: null,
  director: null,
  genres: const [],
  cast: const [],
  likes: 0,
  dislikes: 0,
  isSerial: false,
  isFavorited: false,
  screenshots: const [],
  related: const [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var saved = 0;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  setUp(() async {
    saved = 0;
    await getIt.reset();
    getIt.registerSingleton<NavController>(NavController());
  });

  Future<void> show(
    WidgetTester tester,
    Widget child, {
    String language = 'en',
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => child),
        for (final path in ['/main', '/watch-services'])
          GoRoute(
            path: path,
            builder: (_, _) => Scaffold(body: Text(path)),
          ),
      ],
    );
    await tester.runAsync(() async {
      await tester.pumpWidget(
        EasyLocalization(
          key: UniqueKey(),
          supportedLocales: [Locale(language)],
          startLocale: Locale(language),
          path: 'assets/translations',
          assetLoader: const _Translations(),
          saveLocale: false,
          child: Builder(
            builder: (context) => MaterialApp.router(
              routerConfig: router,
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
  }

  Widget card(String provider) => Scaffold(
    body: SingleChildScrollView(
      child: NotHereCard(detail: _title(provider), onSave: () => saved++),
    ),
  );

  testWidgets('a film says it is not here and where it is', (tester) async {
    await show(tester, card('cat:tmdb'));
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    expect(find.byType(AppPrimaryButton), findsOneWidget);

    await tester.tap(find.byType(AppSecondaryButton));
    expect(saved, 1);

    // No public page to open, so the app's own list of services.
    await tester.tap(find.byType(AppPrimaryButton));
    await tester.pumpAndSettle();
    expect(find.text('/watch-services'), findsOneWidget);
  });

  testWidgets('a book has nowhere to be watched', (tester) async {
    await show(tester, card('cat:anilist-manga'));
    expect(find.byType(AppPrimaryButton), findsNothing);
    expect(find.byType(AppSecondaryButton), findsOneWidget);
  });

  testWidgets('the unavailable page leads back into the app', (tester) async {
    await show(tester, const UnavailablePage());
    await tester.tap(find.byType(AppPrimaryButton));
    await tester.pumpAndSettle();
    expect(find.text('/main'), findsOneWidget);
  });

  for (final (language, scale) in [
    ('ar', 1.0),
    ('ar', 2.5),
    ('de', 2.5),
    ('ru', 2.5),
    ('uz', 2.5),
    ('vi', 2.5),
  ]) {
    testWidgets('$language at $scale fits a small phone', (tester) async {
      await show(tester, card('cat:tmdb'), language: language, scale: scale);
      expect(tester.takeException(), isNull);
      for (final button in [AppPrimaryButton, AppSecondaryButton]) {
        final box = tester.getRect(find.byType(button));
        expect(box.height, greaterThanOrEqualTo(44), reason: '$button');
        expect(box.left, greaterThanOrEqualTo(0), reason: '$button');
        expect(box.right, lessThanOrEqualTo(320), reason: '$button');
      }
      await show(
        tester,
        const UnavailablePage(),
        language: language,
        scale: scale,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
