// A row of posters used with a plain mouse.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/core/widgets/side_scroll.dart';

void main() {
  late ScrollController page;
  late ScrollController row;
  late int built;

  Future<TestPointer> pump(
    WidgetTester tester, {
    int cards = 20,
    TextDirection direction = TextDirection.ltr,
  }) async {
    page = ScrollController();
    row = ScrollController();
    addTearDown(page.dispose);
    addTearDown(row.dispose);
    built = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: direction,
          child: ListView(
            controller: page,
            children: [
              SizedBox(
                height: 200,
                child: SideScroll(
                  controller: row,
                  builder: (scroll) {
                    built++;
                    return ListView.builder(
                      controller: scroll,
                      scrollDirection: Axis.horizontal,
                      itemExtent: 100,
                      itemCount: cards,
                      itemBuilder: (_, i) => Text('card $i'),
                    );
                  },
                ),
              ),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    return TestPointer(1, PointerDeviceKind.mouse);
  }

  Future<void> hover(WidgetTester tester, TestPointer mouse) async {
    await tester.sendEventToBinding(
      mouse.addPointer(location: const Offset(400, 100)),
    );
    await tester.pumpAndSettle();
  }

  bool shown(WidgetTester tester, String tooltip) =>
      tester
          .widget<AnimatedOpacity>(
            find.ancestor(
              of: find.byTooltip(tooltip),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity ==
      1;

  testWidgets('arrows come with the mouse, and only where there is more', (
    tester,
  ) async {
    final mouse = await pump(tester);
    expect(shown(tester, 'Next page'), isFalse);

    await hover(tester, mouse);
    expect(shown(tester, 'Next page'), isTrue);
    expect(shown(tester, 'Previous page'), isFalse);
    expect(built, 1, reason: 'hovering rebuilds the arrows, not the row');

    await tester.tap(
      find.byTooltip('Next page'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(row.offset, closeTo(680, 1), reason: '85 % of an 800 px row');
    expect(shown(tester, 'Previous page'), isTrue);

    await tester.tap(
      find.byTooltip('Next page'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(row.offset, row.position.maxScrollExtent);
    expect(shown(tester, 'Next page'), isFalse);
  });

  testWidgets('two quick presses go two pages', (tester) async {
    final mouse = await pump(tester, cards: 60);
    await hover(tester, mouse);
    await tester.tap(
      find.byTooltip('Next page'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(
      find.byTooltip('Next page'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(row.offset, closeTo(1360, 1));
  });

  testWidgets('a row that fits has no arrows', (tester) async {
    final mouse = await pump(tester, cards: 5);
    await hover(tester, mouse);
    expect(shown(tester, 'Next page'), isFalse);
    expect(shown(tester, 'Previous page'), isFalse);
  });

  testWidgets('the wheel moves the page, never the row', (tester) async {
    final mouse = await pump(tester);
    await hover(tester, mouse);
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
    await tester.pump();
    expect(page.offset, 120);
    expect(row.offset, 0);
  });

  for (final (name, delta) in const [
    ('Windows and Linux', Offset(0, 120)),
    ('macOS, which turns the wheel itself', Offset(120, 0)),
  ]) {
    for (final direction in TextDirection.values) {
      testWidgets('Shift and the wheel move the row: $name, $direction', (
        tester,
      ) async {
        final mouse = await pump(tester, direction: direction);
        await hover(tester, mouse);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendEventToBinding(mouse.scroll(delta));
        await tester.pump();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        expect(row.offset, 120);
        expect(page.offset, 0);
      });
    }
  }

  testWidgets('right to left, the next page is on the left', (tester) async {
    final mouse = await pump(tester, direction: TextDirection.rtl);
    await hover(tester, mouse);
    expect(tester.getCenter(find.byTooltip('Next page')).dx, lessThan(100));
    expect(
      find.descendant(
        of: find.byTooltip('Next page'),
        matching: find.byIcon(Icons.chevron_left_rounded),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a phone gets the plain row', (tester) async {
    debugPhoneLayout = true;
    addTearDown(() => debugPhoneLayout = false);
    await pump(tester);
    expect(find.byType(Tooltip), findsNothing);
    expect(
      find.descendant(
        of: find.byType(SideScroll),
        matching: find.byType(Stack),
      ),
      findsNothing,
    );
  });
}
