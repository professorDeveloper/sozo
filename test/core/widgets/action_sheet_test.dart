// What a right click on a card opens at a computer.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/core/widgets/action_sheet.dart';

import '../../support/desktop_app.dart';

void main() {
  int? picked;

  setUp(() {
    DesktopInput.debugReset();
    DesktopInput.watch();
    picked = null;
  });

  Future<void> pump(WidgetTester tester) async {
    setWindow(tester, const Size(1366, 768));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            Future<void> open() async => picked = await showActionSheet<int>(
              context,
              title: 'A film',
              actions: const [
                SheetAction(value: 1, icon: Icons.play_arrow, label: 'Watch'),
                SheetAction(value: 2, icon: Icons.add, label: 'Add'),
              ],
            );
            return HoverTap(
              onTap: () {},
              onLongPress: open,
              onSecondaryTap: open,
              child: const SizedBox.expand(),
            );
          },
        ),
      ),
    );
  }

  Future<void> rightClick(WidgetTester tester, Offset at) async {
    await tester.tapAt(
      at,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a right click opens a menu at the pointer', (tester) async {
    await pump(tester);
    await rightClick(tester, const Offset(500, 300));
    expect(find.byType(Dialog), findsNothing);
    final menu = tester.getRect(find.text('A film'));
    expect(menu.left, inInclusiveRange(500, 530));
    expect(menu.top, inInclusiveRange(300, 330));

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(picked, 2);
  });

  testWidgets('in a corner the whole menu stays inside the window', (
    tester,
  ) async {
    await pump(tester);
    await rightClick(tester, const Offset(1360, 762));
    for (final text in ['A film', 'Watch', 'Add']) {
      final rect = tester.getRect(find.text(text));
      expect(rect.right, lessThan(1366));
      expect(rect.bottom, lessThan(768));
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Watch'), findsNothing);
  });

  testWidgets('the menu key opens the actions of the focused card', (
    tester,
  ) async {
    await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Watch'), findsOneWidget);
  });

  testWidgets('a phone keeps its sheet', (tester) async {
    debugPhoneLayout = true;
    addTearDown(() => debugPhoneLayout = false);
    await pump(tester);
    setWindow(tester, const Size(390, 844));
    await tester.pump();
    await tester.longPress(find.byType(HoverTap));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });
}
