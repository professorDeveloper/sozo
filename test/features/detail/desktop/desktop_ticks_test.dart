import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/presentation/widgets/desktop_seek_hover.dart';
import 'package:soplay/features/detail/presentation/widgets/select_builder.dart';

void main() {
  testWidgets('100 ticks of a playing film redraw a subtitle line twice', (
    tester,
  ) async {
    final position = ValueNotifier(0);
    addTearDown(position.dispose);
    var builds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SelectBuilder<String>(
          listenable: position,
          select: () => position.value < 50 ? 'one' : 'two',
          builder: (_, line) {
            builds++;
            return Text(line);
          },
        ),
      ),
    );
    for (var i = 1; i <= 100; i++) {
      position.value = i;
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('two'), findsOneWidget);
    expect(builds, 2);
  });

  test('the place under the mouse, both ways round', () {
    double at(double x, {bool rtl = false}) =>
        seekFractionAt(x, width: 432, inset: 16, rtl: rtl);
    expect(at(16), 0);
    expect(at(216), 0.5);
    expect(at(430), 1);
    expect(at(116), 0.25);
    expect(at(116, rtl: true), 0.75);
  });

  testWidgets('resting on the bar shows the time there and leaves the bar be', (
    tester,
  ) async {
    var bars = 0;
    Widget host({bool enabled = true}) => MaterialApp(
      home: Align(
        alignment: Alignment.bottomLeft,
        child: SizedBox(
          width: 432,
          child: DesktopSeekHover(
            enabled: enabled,
            total: const Duration(minutes: 100),
            cardWidth: 100,
            card: (at, _) => Text('${at.inMinutes}'),
            child: Builder(
              builder: (_) {
                bars++;
                return const SizedBox(height: 32, width: 432);
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(host());
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(10, 10));
    await mouse.moveTo(const Offset(216, 584));
    await tester.pump();
    expect(find.text('50'), findsOneWidget);
    await mouse.moveTo(const Offset(116, 584));
    await tester.pump();
    expect(find.text('25'), findsOneWidget);
    expect(bars, 1);
    await mouse.moveTo(const Offset(116, 200));
    await tester.pump();
    expect(find.byType(Text), findsNothing);

    // The thumb being dragged has its own card.
    await mouse.moveTo(const Offset(216, 584));
    await tester.pumpWidget(host(enabled: false));
    expect(find.byType(Text), findsNothing);
  });
}
