import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Material, MaterialApp, TextField;
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/playback/desktop_keys.dart';
import 'package:soplay/features/detail/presentation/widgets/desktop_player_keys.dart';

/// What the letter key types with a Russian layout switched on.
LogicalKeyboardKey typed(String char) => LogicalKeyboardKey(char.codeUnitAt(0));

void main() {
  const l = LogicalKeyboardKey.new;

  test('a Russian layout finds every letter and sign by its place', () {
    const place = {
      'л': (PhysicalKeyboardKey.keyK, LogicalKeyboardKey.keyK),
      'о': (PhysicalKeyboardKey.keyJ, LogicalKeyboardKey.keyJ),
      'д': (PhysicalKeyboardKey.keyL, LogicalKeyboardKey.keyL),
      'ь': (PhysicalKeyboardKey.keyM, LogicalKeyboardKey.keyM),
      'а': (PhysicalKeyboardKey.keyF, LogicalKeyboardKey.keyF),
      'ш': (PhysicalKeyboardKey.keyI, LogicalKeyboardKey.keyI),
      'ы': (PhysicalKeyboardKey.keyS, LogicalKeyboardKey.keyS),
      'ф': (PhysicalKeyboardKey.keyA, LogicalKeyboardKey.keyA),
      'з': (PhysicalKeyboardKey.keyP, LogicalKeyboardKey.keyP),
      'т': (PhysicalKeyboardKey.keyN, LogicalKeyboardKey.keyN),
      'с': (PhysicalKeyboardKey.keyC, LogicalKeyboardKey.keyC),
      'б': (PhysicalKeyboardKey.comma, LogicalKeyboardKey.comma),
      'ю': (PhysicalKeyboardKey.period, LogicalKeyboardKey.period),
      'х': (PhysicalKeyboardKey.bracketLeft, LogicalKeyboardKey.bracketLeft),
      'ъ': (PhysicalKeyboardKey.bracketRight, LogicalKeyboardKey.bracketRight),
    };
    for (final e in place.entries) {
      expect(playerKeyOf(typed(e.key), e.value.$1), e.value.$2, reason: e.key);
    }
  });

  test('AZERTY keeps the letter printed on the key', () {
    expect(
      playerKeyOf(LogicalKeyboardKey.keyA, PhysicalKeyboardKey.keyQ),
      LogicalKeyboardKey.keyA,
    );
    expect(
      playerKeyOf(l(0xE9), PhysicalKeyboardKey.digit2),
      LogicalKeyboardKey.digit2,
    );
  });

  test('Shift makes , and . the speed keys, however they are reported', () {
    for (final (logical, physical, want) in [
      (
        LogicalKeyboardKey.comma,
        PhysicalKeyboardKey.comma,
        LogicalKeyboardKey.bracketLeft,
      ),
      (
        LogicalKeyboardKey.greater,
        PhysicalKeyboardKey.period,
        LogicalKeyboardKey.bracketRight,
      ),
      (typed('Ю'), PhysicalKeyboardKey.period, LogicalKeyboardKey.bracketRight),
      // Shift and / is a comma in Russian; it is still the help key.
      (
        LogicalKeyboardKey.comma,
        PhysicalKeyboardKey.slash,
        LogicalKeyboardKey.slash,
      ),
    ]) {
      expect(playerKeyOf(logical, physical, shift: true), want);
    }
  });

  test('named keys go through untouched', () {
    for (final k in [
      LogicalKeyboardKey.f11,
      LogicalKeyboardKey.escape,
      LogicalKeyboardKey.mediaPlayPause,
      LogicalKeyboardKey.numpad4,
      LogicalKeyboardKey.home,
    ]) {
      expect(playerKeyOf(k, PhysicalKeyboardKey.keyQ), k);
    }
  });

  group('DesktopPlayerKeys', () {
    late List<LogicalKeyboardKey> got;
    late FocusNode node;

    Future<void> pump(WidgetTester tester, {Widget? inside}) async {
      got = [];
      node = FocusNode();
      addTearDown(node.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: DesktopPlayerKeys(
              focusNode: node,
              onKey: (k, {required repeat}) {
                got.add(k);
                return true;
              },
              child: inside ?? const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('F with a Russian layout arrives as F', (tester) async {
      await pump(tester);
      // Straight to the node: the test keyboard has no Cyrillic letters.
      final result = FocusManager.instance.primaryFocus!.onKeyEvent!(
        node,
        KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.keyF,
          logicalKey: typed('а'),
          character: 'а',
          timeStamp: Duration.zero,
        ),
      );
      expect(result, KeyEventResult.handled);
      expect(got, [LogicalKeyboardKey.keyF]);
    });

    testWidgets('typing in a field is typing', (tester) async {
      await pump(tester, inside: const TextField());
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(got, isEmpty);
    });

    testWidgets('Ctrl and the letter is not the letter', (tester) async {
      await pump(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      got.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(got, isEmpty);
    });
  });
}
