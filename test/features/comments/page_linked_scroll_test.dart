import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/comments/presentation/widgets/page_linked_scroll.dart';

/// A page with a 300 pt header over a panel as tall as the window, the way the
/// comments sit on the title page.
void main() {
  late ScrollController page;
  late PageLinkedScrollController list;

  Future<void> pump(WidgetTester tester, {int comments = 40}) async {
    page = ScrollController();
    addTearDown(page.dispose);
    ScrollableState? around;
    list = PageLinkedScrollController(() => around?.position);
    addTearDown(list.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            controller: page,
            physics: const ClampingScrollPhysics(),
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 300)),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 600,
                  child: Builder(
                    builder: (context) {
                      around = Scrollable.maybeOf(context, axis: Axis.vertical);
                      return ListView.builder(
                        controller: list,
                        physics: const ClampingScrollPhysics(),
                        itemCount: comments,
                        itemBuilder: (_, i) =>
                            SizedBox(height: 50, child: Text('comment $i')),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  const inList = Offset(400, 500);

  testWidgets('going down, the page goes first and then the comments', (
    tester,
  ) async {
    await pump(tester);
    final gesture = await tester.startGesture(inList);
    await gesture.moveBy(const Offset(0, -kPanSlop));
    await gesture.moveBy(const Offset(0, -200));
    expect(page.offset, greaterThan(150));
    expect(list.offset, 0);

    await gesture.moveBy(const Offset(0, -200));
    expect(page.offset, 300);
    expect(list.offset, greaterThan(50), reason: 'in one drag');
    await gesture.up();
  });

  testWidgets('going back up, the comments go first and then the page', (
    tester,
  ) async {
    await pump(tester);
    page.jumpTo(300);
    list.jumpTo(100);
    await tester.pump();
    final gesture = await tester.startGesture(const Offset(400, 100));
    await gesture.moveBy(const Offset(0, kPanSlop));
    await gesture.moveBy(const Offset(0, 60));
    expect(page.offset, 300);
    expect(list.offset, lessThan(60));

    await gesture.moveBy(const Offset(0, 200));
    expect(list.offset, 0);
    expect(page.offset, lessThan(200));
    await gesture.up();
  });

  testWidgets('a flick over the comments carries the page to its end', (
    tester,
  ) async {
    await pump(tester);
    await tester.flingFrom(inList, const Offset(0, -80), 1500);
    await tester.pumpAndSettle();
    expect(page.offset, 300);

    await tester.flingFrom(inList, const Offset(0, -80), 1500);
    await tester.pumpAndSettle();
    expect(list.offset, greaterThan(100));

    list.jumpTo(0);
    await tester.pump();
    await tester.flingFrom(const Offset(400, 100), const Offset(0, 80), 2500);
    await tester.pumpAndSettle();
    expect(page.offset, lessThan(100));
  });

  testWidgets('the wheel does the same', (tester) async {
    await pump(tester);
    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(inList);
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 350)));
    await tester.pump();
    expect(page.offset, 300);
    expect(list.offset, 50);
  });

  testWidgets('a short list leaves the drag to the page', (tester) async {
    await pump(tester, comments: 3);
    await tester.dragFrom(const Offset(400, 350), const Offset(0, -200));
    await tester.pump();
    expect(page.offset, greaterThan(150));
  });
}
