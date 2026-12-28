import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/theme/app_accent.dart';
import 'package:soplay/core/theme/app_palette.dart';
import 'package:soplay/core/theme/app_theme.dart';
import 'package:soplay/features/profile/presentation/pages/appearance_page.dart';
import 'package:soplay/features/profile/presentation/widgets/theme_preview.dart';

/// Layout guards for the Appearance page's two colour samples.
///
/// Two things about the setup are load-bearing:
///
/// **[ThemePreview] takes no palette.** It paints through `AppColors`, which
/// reads [AppPalette.current] — deliberately, so the preview shows the exact
/// globals the app's other call sites read rather than a parallel copy. These
/// tests therefore swap the global, pump, and put it back.
///
/// **Text is wider here than in the app.** `flutter test` renders with the
/// FlutterTest font, where every glyph is a full em square, so a label is
/// roughly twice the width a real font gives it. That makes these a
/// deliberately pessimistic width check: anything that fits here fits at any
/// translation.
void main() {
  final original = AppPalette.current;

  tearDown(() => AppPalette.current = original);

  Future<void> pumpAt(WidgetTester tester, Widget child, double width) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: Center(
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    );
  }

  group('ThemePreview', () {
    // Appearance hands it the page's content width, so these are a mid-size
    // phone and a small one rather than an arbitrary canvas.
    for (final width in [328.0, 288.0]) {
      testWidgets('fits ${width.toInt()}px wide at every accent and darkness', (
        tester,
      ) async {
        for (final accent in AppAccent.presets) {
          for (final darkness in AppDarkness.values) {
            AppPalette.current = AppPalette.resolve(
              accent: accent,
              darkness: darkness,
            );
            await pumpAt(tester, const ThemePreview(), width);
            expect(
              tester.takeException(),
              isNull,
              reason: '${accent.id} / ${darkness.name} overflowed at $width',
            );
          }
        }
      });
    }

    testWidgets('sample interactions stay local and survive palette changes', (
      tester,
    ) async {
      await pumpAt(tester, const ThemePreview(), 288);
      await tester.tap(find.text('720p'));
      await tester.tap(find.byIcon(Icons.bookmark_border_rounded));
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
      expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);
      AppPalette.current = AppPalette.resolve(
        accent: AppAccent.presets.last,
        darkness: AppDarkness.black,
        tintNav: true,
      );
      await pumpAt(tester, const ThemePreview(), 288);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a custom accent renders too', (tester) async {
      AppPalette.current = AppPalette.resolve(
        accent: AppAccent.custom(const Color(0xFFFFFF00)),
        darkness: AppDarkness.black,
      );
      await pumpAt(tester, const ThemePreview(), 328);
      expect(tester.takeException(), isNull);
    });
  });

  // The custom accent sheet's sliders are hand-rolled rather than [Slider]s,
  // so nothing gives them a role, a spoken value or an adjust action for free.
  // No translations are loaded here, so every `.tr()` renders as its own key.
  group('custom accent sliders', () {
    Future<void> openSheet(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => showCustomAccentSheet(
                  ctx,
                  initial: const Color(0xFF2E7D32),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('each one announces itself as a slider with a value', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openSheet(tester);

      for (final label in const [
        'appearance.custom_hue',
        'appearance.custom_saturation',
        'appearance.custom_lightness',
      ]) {
        expect(
          tester.getSemantics(find.bySemanticsLabel(label)),
          isSemantics(isSlider: true, label: label, hasIncreaseAction: true),
          reason: '$label is not reachable with a screen reader',
        );
      }
      semantics.dispose();
    });

    testWidgets('a swipe moves the value a screen reader can hear', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openSheet(tester);

      final hueFinder = find.semantics.byLabel('appearance.custom_hue');
      final before = hueFinder.evaluate().single.value;
      tester.semantics.increase(hueFinder);
      await tester.pumpAndSettle();
      final after = tester
          .getSemantics(find.bySemanticsLabel('appearance.custom_hue'))
          .value;
      expect(after, isNot(before));
      expect(after, endsWith('°'));

      // Hue is read in degrees and the other two in per cent: a percentage of
      // a colour wheel would tell a listener nothing about which colour they
      // are on.
      final lightness = tester.getSemantics(
        find.bySemanticsLabel('appearance.custom_lightness'),
      );
      expect(
        lightness.value,
        endsWith('%'),
        reason: 'lightness reads as a percentage',
      );
      semantics.dispose();
    });
  });

  group('DarknessSample', () {
    // This one really is pinned to 240 by the accent sheet.
    testWidgets('fits its 240px box at every accent', (tester) async {
      for (final accent in AppAccent.presets) {
        for (final darkness in AppDarkness.values) {
          await pumpAt(
            tester,
            DarknessSample(
              palette: AppPalette.resolve(accent: accent, darkness: darkness),
            ),
            240,
          );
          expect(
            tester.takeException(),
            isNull,
            reason: '${accent.id} / ${darkness.name} overflowed',
          );
        }
      }
    });
  });
}
