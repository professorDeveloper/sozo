// At a computer what can be clicked shows a hand and answers the keyboard, and
// a wider window gets more columns. Nothing of it on a phone.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/glass/glass_circle_button.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_theme.dart';
import 'package:soplay/core/widgets/app_chip.dart';
import 'package:soplay/features/home/presentation/pages/genres_page.dart';
import 'package:soplay/features/search/presentation/widgets/genre_tile.dart';
import 'package:soplay/features/profile/presentation/widgets/settings_tiles.dart';
import 'package:soplay/features/search/domain/entities/genre_entity.dart';
import 'package:soplay/features/trivia/presentation/widgets/cast_card.dart';
import 'package:soplay/features/trivia/presentation/widgets/popular_cast_grid.dart';

import '../../support/desktop_app.dart';

void main() {
  setUpAll(() async {
    await prepareTranslations();
    await loadRealFonts();
  });

  late int taps;
  Widget controls() {
    void tap() => taps++;
    return MaterialApp(
      theme: AppTheme.dark,
      home: Scaffold(
        body: Column(
          children: [
            IconButton(onPressed: tap, icon: const Icon(Icons.abc)),
            TextButton(onPressed: tap, child: const Text('text')),
            FilledButton(onPressed: tap, child: const Text('filled')),
            OutlinedButton(onPressed: tap, child: const Text('outlined')),
            AppChip(label: 'chip', onTap: tap),
            TapArea(onTap: tap, child: const Text('area')),
            GlassCircleButton(
              icon: Icons.close,
              semanticLabel: 'Close',
              onTap: tap,
            ),
          ],
        ),
      ),
    );
  }

  List<Finder> all() => [
    find.byIcon(Icons.abc),
    for (final name in ['text', 'filled', 'outlined', 'chip', 'area'])
      find.text(name),
    find.byIcon(Icons.close),
  ];

  MouseCursor cursorAt(WidgetTester tester, Finder finder) {
    final result = HitTestResult();
    tester.binding.hitTestInView(
      result,
      tester.getCenter(finder),
      tester.view.viewId,
    );
    return result.path
        .map((e) => e.target)
        .whereType<MouseTrackerAnnotation>()
        .map((a) => a.cursor)
        .firstWhere(
          (c) => c != MouseCursor.defer,
          orElse: () => MouseCursor.defer,
        );
  }

  testWidgets('a hand over every kind of button', (tester) async {
    taps = 0;
    await tester.pumpWidget(controls());
    for (final button in all()) {
      expect(
        cursorAt(tester, button),
        SystemMouseCursors.click,
        reason: '$button',
      );
    }
  });

  testWidgets('and Tab with Enter or Space presses each', (tester) async {
    taps = 0;
    await tester.pumpWidget(controls());
    for (var i = 0; i < all().length; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(
        i.isEven ? LogicalKeyboardKey.enter : LogicalKeyboardKey.space,
      );
      await tester.pumpAndSettle();
      expect(taps, i + 1);
    }
  });

  testWidgets('a phone has what it had', (tester) async {
    debugPhoneLayout = true;
    addTearDown(() => debugPhoneLayout = false);
    taps = 0;
    await tester.pumpWidget(controls());
    for (final button in all()) {
      expect(cursorAt(tester, button), isNot(SystemMouseCursors.click));
      await tester.tap(button);
    }
    expect(taps, all().length);
    expect(find.byType(HoverTap), findsNothing);
    expect(find.byType(Tooltip), findsNothing);
  });

  test('columns come with the width at a computer alone', () {
    int across(double w) => columnsAcross(w, least: 4, tile: 280);
    expect(
      [across(1000), across(1366), across(1920), across(2560)],
      [4, 4, 6, 9],
    );
    debugPhoneLayout = true;
    addTearDown(() => debugPhoneLayout = false);
    expect(across(2560), 4);
  });

  for (final width in const [800.0, 1000.0, 1366.0, 1920.0, 2560.0]) {
    testWidgets('genres at $width are cards, not posters of a wall', (
      tester,
    ) async {
      setWindow(tester, Size(width, 768));
      await tester.pumpWidget(
        desktopApp(
          home: GenresPage(
            genres: [
              for (var i = 0; i < 40; i++)
                GenreEntity(
                  provider: 'fixture',
                  slug: 'genre-$i',
                  image: '',
                  url: '',
                ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(GenreTile).first).width,
        inInclusiveRange(200, 345),
      );
      final field = tester.getRect(find.byType(TextField));
      expect(field.width, lessThanOrEqualTo(720));
      expect(field.left, 16);
    });
  }

  testWidgets('people to pick from fill a wide window side by side', (
    tester,
  ) async {
    setWindow(tester, const Size(1920, 1080));
    await tester.pumpWidget(
      desktopApp(home: const Scaffold(body: CastGridSkeleton())),
    );
    await tester.pump();
    expect(
      tester.getSize(find.byType(CastCardSkeleton).first).width,
      inInclusiveRange(100, 132),
    );
    debugPhoneLayout = true;
    addTearDown(() => debugPhoneLayout = false);
    await tester.pumpWidget(const SizedBox());
    setWindow(tester, const Size(390, 844));
    await tester.pumpWidget(
      desktopApp(home: const Scaffold(body: CastGridSkeleton())),
    );
    await tester.pump();
    expect(
      tester.getSize(find.byType(CastCardSkeleton).first).width,
      closeTo((390 - 24 - 16) / 3, 0.1),
    );
  });

  for (final width in const [800.0, 1366.0, 1920.0, 2560.0]) {
    testWidgets('settings at $width are a column to read', (tester) async {
      setWindow(tester, Size(width, 768));
      await tester.pumpWidget(
        desktopApp(
          home: const SettingsPageScaffold(
            title: 'Settings',
            children: [SizedBox(key: Key('row'), height: 40)],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = tester.getRect(find.byKey(const Key('row')));
      expect(row.width, 720 - 2 * 16);
      expect(row.center.dx, width / 2);
      expect(
        tester.getSize(find.byType(ListView)).width,
        width,
        reason: 'the wheel works beside the column too',
      );
    });
  }
}
