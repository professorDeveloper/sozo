import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/entities/screenshot_entity.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_screenshots.dart';

void main() {
  Future<void> open(
    WidgetTester tester, {
    int at = 0,
    TextDirection direction = TextDirection.ltr,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            Directionality(textDirection: direction, child: child!),
        home: Scaffold(
          body: DetailScreenshotsSection(
            screenshots: [
              for (var i = 0; i < 3; i++)
                ScreenshotEntity(thumb: 't$i.png', full: 'f$i.png'),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.zoom_in_rounded).at(at));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> doubleTap(WidgetTester tester) async {
    await tester.tapAt(const Offset(400, 300));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(400, 300));
    await settle(tester);
  }

  Future<void> swipe(WidgetTester tester) async {
    await tester.dragFrom(const Offset(600, 300), const Offset(-450, 0));
    await settle(tester);
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await settle(tester);
  }

  testWidgets('a zoomed picture keeps the drag to itself', (tester) async {
    await open(tester);
    await doubleTap(tester);
    await swipe(tester);
    expect(find.text('1 / 3'), findsOneWidget);

    await doubleTap(tester);
    await swipe(tester);
    expect(find.text('2 / 3'), findsOneWidget);
  });

  testWidgets('the arrows turn the page and stop at both ends', (tester) async {
    await open(tester, at: 1);
    expect(find.text('2 / 3'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('3 / 3'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('3 / 3'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('1 / 3'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('1 / 3'), findsOneWidget);
  });

  testWidgets('an arrow leaves a zoomed picture, and the next one swipes', (
    tester,
  ) async {
    await open(tester);
    await doubleTap(tester);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('2 / 3'), findsOneWidget);
    await swipe(tester);
    expect(find.text('3 / 3'), findsOneWidget);
  });

  testWidgets('right to left, the arrows follow the pages', (tester) async {
    await open(tester, direction: TextDirection.rtl);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('2 / 3'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('1 / 3'), findsOneWidget);
  });

  testWidgets('a remote reaches the close button and comes back', (
    tester,
  ) async {
    await open(tester);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('2 / 3'), findsOneWidget, reason: 'also from the button');
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('3 / 3'), findsOneWidget);

    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('3 / 3'), findsNothing);
  });

  testWidgets('hidden buttons do not hold the focus', (tester) async {
    await open(tester);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await tester.tapAt(const Offset(400, 300));
    await settle(tester);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('1 / 3'), findsOneWidget, reason: 'still open');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('2 / 3'), findsOneWidget);
  });

  testWidgets('every still and button has a name and a full-size target', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    for (final name in ['general.back', 'general.close']) {
      final button = find.bySemanticsLabel(name);
      expect(button, findsOneWidget);
      expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(44));
    }
    expect(find.bySemanticsLabel('detail.screenshot_of'), findsWidgets);
    semantics.dispose();
  });
}
