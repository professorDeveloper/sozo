import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:showcaseview/showcaseview.dart';
import 'package:soplay/core/navigation/app_tab.dart';
import 'package:soplay/core/theme/app_theme.dart';
import 'package:soplay/features/main/presentation/pages/main_page.dart';
import 'package:soplay/features/main/presentation/widgets/glass_tab_bar.dart';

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

/// The capsule bar (main_page.dart's `_SozoGlassCapsule` over
/// [GlassTabBar]): taps, drags and the lens on both of its materials, in a
/// left-to-right and a right-to-left language.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  final items = [for (final id in kDefaultTabs) kTabRegistry[id]!];

  Future<void> pump(
    WidgetTester tester, {
    required bool glass,
    required ValueChanged<int> onTap,
    String language = 'en',
    GlobalKey? showcase,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      EasyLocalization(
        key: ValueKey('$language-$glass'),
        supportedLocales: const [Locale('en'), Locale('ar')],
        startLocale: Locale(language),
        fallbackLocale: const Locale('en'),
        saveLocale: false,
        path: 'assets/translations',
        assetLoader: const _Translations(),
        child: Builder(
          builder: (context) => MaterialApp(
            theme: AppTheme.dark,
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: glassCapsuleForTest(
                  index: 0,
                  items: items,
                  glass: glass,
                  shortsShowcaseKey: showcase,
                  onTabSelected: onTap,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() => ShowcaseView.register(scope: 'main-nav'));
  tearDown(() => ShowcaseView.getNamed('main-nav').unregister());

  Offset centreOf(WidgetTester tester, int i) =>
      tester.getCenter(find.text(items[i].labelKey.tr()).first);

  for (final glass in [true, false]) {
    final material = glass ? 'glass' : 'solid';

    testWidgets('$material: each tab reports its own index', (tester) async {
      final opened = <int>[];
      await pump(tester, glass: glass, onTap: opened.add);
      for (var i = 0; i < items.length; i++) {
        await tester.tapAt(centreOf(tester, i));
        await tester.pumpAndSettle();
        expect(opened.last, i, reason: '${items[i].id}');
      }
      expect(opened, [for (var i = 0; i < items.length; i++) i]);
    });

    testWidgets('$material: in Arabic the tab under the finger opens', (
      tester,
    ) async {
      final opened = <int>[];
      await pump(tester, glass: glass, onTap: opened.add, language: 'ar');
      for (var i = 0; i < items.length; i++) {
        await tester.tapAt(centreOf(tester, i));
        await tester.pumpAndSettle();
        expect(opened.last, i, reason: 'ar: ${items[i].id}');
      }
      // Home leads from the right.
      expect(
        centreOf(tester, 0).dx,
        greaterThan(centreOf(tester, items.length - 1).dx),
      );
    });

    testWidgets('$material: a drag lands on the tab it is let go over', (
      tester,
    ) async {
      for (final language in ['en', 'ar']) {
        final opened = <int>[];
        final ticks = <MethodCall>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'HapticFeedback.vibrate') ticks.add(call);
            return null;
          },
        );
        await pump(tester, glass: glass, onTap: opened.add, language: language);
        final from = centreOf(tester, 0);
        final to = centreOf(tester, items.length - 1);
        final gesture = await tester.startGesture(from);
        // Slowly, so the release is not a flick.
        for (var step = 1; step <= 20; step++) {
          await gesture.moveTo(Offset.lerp(from, to, step / 20)!);
          await tester.pump(const Duration(milliseconds: 40));
        }
        await tester.pump(const Duration(milliseconds: 200));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(opened, [items.length - 1], reason: language);
        // A selection tick for each tab crossed into.
        expect(ticks.length, items.length - 1, reason: language);
      }
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });
  }

  testWidgets('glass: a lens rises under the finger and goes when it lifts', (
    tester,
  ) async {
    await pump(tester, glass: true, onTap: (_) {});
    expect(find.byKey(GlassTabBar.barKey), findsOneWidget);
    expect(find.byKey(GlassTabBar.lensKey), findsNothing);
    final gesture = await tester.startGesture(centreOf(tester, 2));
    await tester.pumpAndSettle();
    expect(find.byKey(GlassTabBar.lensKey), findsOneWidget);
    // It stands out of the bar.
    final bar = tester.getRect(find.byKey(GlassTabBar.barKey));
    final lens = tester.getRect(find.byKey(GlassTabBar.lensKey));
    expect(lens.height, greaterThan(bar.height));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byKey(GlassTabBar.lensKey), findsNothing);
  });

  testWidgets('solid: no lens of glass, ever', (tester) async {
    await pump(tester, glass: false, onTap: (_) {});
    final gesture = await tester.startGesture(centreOf(tester, 2));
    await tester.pumpAndSettle();
    expect(find.byKey(GlassTabBar.lensKey), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('the Shorts coach-mark is anchored on the Shorts tab', (
    tester,
  ) async {
    final shorts = items.indexWhere((t) => t.id == TabId.shorts);
    expect(shorts, isNonNegative);
    for (final language in ['en', 'ar']) {
      for (final glass in [true, false]) {
        final key = GlobalKey();
        await pump(
          tester,
          glass: glass,
          onTap: (_) {},
          language: language,
          showcase: key,
        );
        // The key is the showcase's handle, not its widget key.
        final anchor = find.byWidgetPredicate(
          (w) => w is Showcase && w.showcaseKey == key,
        );
        expect(anchor, findsOneWidget, reason: '$language $glass');
        expect(
          tester.getCenter(anchor).dx,
          moreOrLessEquals(centreOf(tester, shorts).dx, epsilon: 1),
          reason: '$language $glass',
        );
      }
    }
  });

  testWidgets('a screen reader finds one selectable tab per destination', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final opened = <int>[];
    await pump(tester, glass: true, onTap: opened.add);
    for (var i = 0; i < items.length; i++) {
      final label = items[i].labelKey.tr();
      final node = find.semantics.byLabel(label);
      expect(node, findsOneWidget, reason: label);
      tester.semantics.tap(node);
      await tester.pumpAndSettle();
      expect(opened.last, i, reason: label);
    }
    semantics.dispose();
  });
}
