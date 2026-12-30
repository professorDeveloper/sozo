// What a screen reader meets on the title page's round buttons.
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_action.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_circle_button.dart';

void main() {
  tearDown(() => debugHoverTapIsDesktopOverride = null);

  Future<List<SemanticsNode>> stops(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Row(children: [child])),
      ),
    );
    return tester.semantics
        .simulatedAccessibilityTraversal()
        .where((n) => n.getSemanticsData().flagsCollection.isButton)
        .toList();
  }

  for (final desktop in [false, true]) {
    testWidgets('one stop with a name and an action, desktop: $desktop', (
      tester,
    ) async {
      debugHoverTapIsDesktopOverride = desktop;
      final handle = tester.ensureSemantics();
      final back = await stops(
        tester,
        DetailCircleButton(
          icon: Icons.arrow_back,
          onTap: () {},
          semanticLabel: 'Back',
        ),
      );
      expect(back.single.label, 'Back');
      expect(
        back.single.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
      );
      expect(find.byTooltip('Back'), findsOneWidget);

      final download = await stops(
        tester,
        DetailAction(icon: Icons.download, label: 'Download', onTap: () {}),
      );
      expect(download.single.label, 'Download');
      expect(
        download.single.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
      );
      handle.dispose();
    });
  }

  testWidgets('a button that is off is still a button', (tester) async {
    final handle = tester.ensureSemantics();
    final off = await stops(
      tester,
      const DetailCircleButton(
        icon: Icons.add,
        onTap: null,
        semanticLabel: 'Save',
      ),
    );
    expect(off.single.label, 'Save');
    expect(
      off.single.getSemanticsData().flagsCollection.isEnabled,
      Tristate.isFalse,
    );
    handle.dispose();
  });
}
