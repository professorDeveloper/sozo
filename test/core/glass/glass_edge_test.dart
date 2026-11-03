import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/glass/app_glass.dart';
import 'package:soplay/core/glass/glass_sense.dart';
import 'package:soplay/core/glass/glass_surface.dart';

/// The bar glass (lib/core/glass/glass_edge.dart): the one glass with the
/// geometry of something fixed to a screen edge, in place of the nine
/// hand-rolled `BackdropFilter`s the screens each grew.
void main() {
  Future<void> pump(
    WidgetTester tester, {
    double visibility = 1,
    GlassEdgeSide side = GlassEdgeSide.top,
    bool reduce = false,
    bool contrast = false,
  }) => tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(highContrast: contrast),
      child: MaterialApp(
        home: GlassSenseScope(
          reduceTransparency: reduce,
          child: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: 90,
              width: 400,
              child: GlassEdge(
                side: side,
                visibility: visibility,
                child: const Text('SOZO', textDirection: TextDirection.ltr),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  group('the bar glass', () {
    testWidgets('without the shader it is a blur under the recipe tint', (
      tester,
    ) async {
      await pump(tester);
      expect(find.byType(BackdropFilter), findsOneWidget);
      // Clipped to its rectangle: a bar has no corners of its own.
      expect(find.byType(ClipRect), findsWidgets);
      expect(find.byType(ClipPath), findsNothing);
    });

    testWidgets('Reduce Transparency puts an opaque fill there', (
      tester,
    ) async {
      await pump(tester, reduce: true);
      expect(find.byType(BackdropFilter), findsNothing);
      final fill = tester.widgetList<ColoredBox>(find.byType(ColoredBox));
      expect(
        fill.any((b) => b.color == GlassRecipe.of(GlassKind.regular).opaque),
        isTrue,
        reason: 'the bar should put down the recipe opaque, '
            'not a tint over the page',
      );
    });

    testWidgets('a bar nobody has scrolled to costs no read of the screen', (
      tester,
    ) async {
      await pump(tester, visibility: 0);
      expect(
        find.byType(BackdropFilter),
        findsNothing,
        reason: 'a BackdropFilter at sigma 0 still allocates a save layer',
      );
      // What stands on the bar is still there — only the glass is gone.
      expect(find.text('SOZO'), findsOneWidget);
    });

    testWidgets('scrolled a little, the glass is thin but there', (
      tester,
    ) async {
      await pump(tester, visibility: 0.3);
      expect(find.byType(BackdropFilter), findsOneWidget);
      final blur = tester.widget<BackdropFilter>(find.byType(BackdropFilter));
      expect(blur.enabled, isTrue);
      expect(blur.filter, isNot(equals(ui.ImageFilter.blur())));
    });

    testWidgets('what stands on the bar is drawn over its glass', (
      tester,
    ) async {
      await pump(tester);
      final label = tester.getTopLeft(find.text('SOZO'));
      expect(label.dy, lessThan(90));
    });
  });

  group('the one lit edge', () {
    // The rim is painted; what is asserted is the painter's answer, since a
    // CustomPainter's strokes are not in the widget tree.
    _EdgePainter rim(WidgetTester tester) {
      final paints = tester.widgetList<CustomPaint>(find.byType(CustomPaint));
      final found = paints
          .map((p) => p.foregroundPainter)
          .whereType<CustomPainter>()
          .where((p) => p.runtimeType.toString() == '_EdgeRim')
          .toList();
      expect(found, hasLength(1), reason: 'one rim, on the parting edge');
      return _EdgePainter(found.single);
    }

    testWidgets('a top bar lights its foot, a bottom bar its top', (
      tester,
    ) async {
      await pump(tester);
      final top = rim(tester).lines(const Size(400, 90));
      expect(top, isNotEmpty);
      for (final l in top) {
        expect(l.dy, closeTo(90, 1.5), reason: 'drawn at the foot');
      }

      await pump(tester, side: GlassEdgeSide.bottom);
      final bottom = rim(tester).lines(const Size(400, 90));
      expect(bottom, isNotEmpty);
      for (final l in bottom) {
        expect(l.dy, closeTo(0, 1.5), reason: 'drawn along the top');
      }
    });

    testWidgets('Increase Contrast swaps both strokes for one crisp edge', (
      tester,
    ) async {
      await pump(tester, contrast: true);
      final lines = rim(tester).lines(const Size(400, 90));
      expect(lines, hasLength(1));
      expect(lines.single.width, 1);
      expect(
        lines.single.color.a,
        closeTo(GlassRecipe.of(GlassKind.regular).contrastEdge.a, 0.001),
      );
    });

    testWidgets('a thinner bar has a fainter edge, never a fading line', (
      tester,
    ) async {
      await pump(tester);
      final full = rim(tester).lines(const Size(400, 90)).first.color.a;
      await pump(tester, visibility: 0.5);
      final half = rim(tester).lines(const Size(400, 90)).first.color.a;
      expect(half, closeTo(full / 2, 0.01));
    });

    testWidgets('nothing is drawn on a bar with no height', (tester) async {
      await pump(tester);
      expect(rim(tester).lines(Size.zero), isEmpty);
    });
  });
}

/// Runs a `_EdgeRim` onto a canvas that records the lines it drew: the
/// painter is private to the glass library, so it is exercised the way the
/// screen sees it rather than reached into.
class _EdgePainter {
  _EdgePainter(this.painter);

  final CustomPainter painter;

  List<({double dy, double width, Color color})> lines(Size size) {
    final spy = _LineSpy();
    painter.paint(spy, size);
    return spy.drawn;
  }
}

/// A canvas that keeps the horizontal lines drawn on it and drops the rest.
class _LineSpy implements Canvas {
  final drawn = <({double dy, double width, Color color})>[];

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) =>
      drawn.add((dy: p1.dy, width: paint.strokeWidth, color: paint.color));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
