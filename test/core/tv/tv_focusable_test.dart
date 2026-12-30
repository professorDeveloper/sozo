import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/tv/tv.dart';
import 'package:soplay/core/system/platform_utils.dart' show debugSetTvPlatform;

void main() {
  setUp(() => debugSetTvPlatform(true));
  tearDown(() => debugSetTvPlatform(false));

  testWidgets('a key let go here but pressed elsewhere is not a press', (
    tester,
  ) async {
    var pressed = 0;
    var held = 0;
    final button = FocusNode();
    final card = FocusNode();
    addTearDown(button.dispose);
    addTearDown(card.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            Focus(focusNode: button, child: const SizedBox()),
            TvFocusable(
              focusNode: card,
              onPressed: () => pressed++,
              onLongPressed: () => held++,
              child: const SizedBox(width: 40, height: 40),
            ),
          ],
        ),
      ),
    );

    // OK on a dialog's button closes it on the way down.
    button.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    card.requestFocus();
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    expect(pressed, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect((pressed, held), (1, 0));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    expect((pressed, held), (1, 1));
    await tester.pumpAndSettle();
  });
}
