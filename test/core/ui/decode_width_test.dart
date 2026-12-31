import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/ui/decode_width.dart';

void main() {
  group('decodeWidthFor', () {
    test('never decodes smaller than the slot draws', () {
      // Rounding down would soften every poster by a little; rounding up
      // cannot, which is why the step goes the way it does.
      for (final logical in [1.0, 63.0, 118.0, 152.0, 160.0, 400.0]) {
        final w = decodeWidthFor(logical, 2.0)!;
        expect(
          w,
          greaterThanOrEqualTo((logical * 2.0).ceil()),
          reason: 'a ${logical}pt slot at 2x',
        );
      }
    });

    test(
      'lands on a fixed step, so a window drag does not mint a new key per frame',
      () {
        // The decode width is part of the image cache key. Taken raw from a
        // LayoutBuilder it changes with every pixel of a drag — sixty full
        // decodes a second. Stepped, a drag crosses a boundary a few times.
        final widths = <int>{};
        for (double logical = 150.0; logical <= 190.0; logical += 0.5) {
          widths.add(decodeWidthFor(logical, 2.0)!);
        }
        expect(
          widths.length,
          lessThanOrEqualTo(2),
          reason: '40 logical points of drag at 2x must not produce 80 keys',
        );
        for (final w in widths) {
          expect(w % decodeWidthStep, 0);
        }
      },
    );

    test(
      'follows the device pixel ratio, so a 2x screen still gets its detail',
      () {
        final at1x = decodeWidthFor(152, 1.0)!;
        final at2x = decodeWidthFor(152, 2.0)!;
        final at3x = decodeWidthFor(152, 3.0)!;
        expect(at1x, lessThan(at2x));
        expect(at2x, lessThan(at3x));
      },
    );

    test(
      'caps, so one oversized source cannot take the whole cache budget',
      () {
        expect(decodeWidthFor(4000, 3.0), maxDecodeWidth);
        expect(decodeWidthFor(100000, 1.0), maxDecodeWidth);
      },
    );

    test(
      'returns null when the width is not known, rather than guessing one',
      () {
        // An unbounded constraint has no width to follow; the caller leaves the
        // decode size unset instead of inventing one.
        expect(decodeWidthFor(double.infinity, 2.0), isNull);
        expect(decodeWidthFor(double.nan, 2.0), isNull);
        expect(decodeWidthFor(0, 2.0), isNull);
        expect(decodeWidthFor(-10, 2.0), isNull);
      },
    );

    test('survives a nonsense device pixel ratio by treating it as 1x', () {
      expect(decodeWidthFor(152, 0), decodeWidthFor(152, 1.0));
      expect(decodeWidthFor(152, double.nan), decodeWidthFor(152, 1.0));
      expect(decodeWidthFor(152, -2), decodeWidthFor(152, 1.0));
    });

    test('a home tile costs far less than its published poster', () {
      // The point of the whole file: a 152pt tile at 2x asks for ~304px, not
      // the 500-plus px the catalogue serves, and the saving is per tile on a
      // screen that holds forty of them.
      expect(decodeWidthFor(152, 2.0)!, lessThan(500));
    });
  });
}
