// The phone's corner player: one size, clear of everything a phone keeps at
// its edges, thrown off a side to close. Plain arithmetic, pinned on an
// iPhone's numbers. The desktop's own geometry is in
// player_dock_geometry_test.dart and must not move.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/player/player_dock.dart';
import 'package:soplay/core/system/platform_utils.dart';

void main() {
  // iPhone 15 Pro, upright: Dynamic Island above, home indicator below.
  const phone = Size(393, 852);
  const notch = EdgeInsets.only(top: 59, bottom: 34);
  const gap = DockGeometry.phoneMargin;
  const film = 16 / 9;

  Rect at(DockCorner c, {double bar = 0, double keyboard = 0}) {
    final insets = DockGeometry.phoneInsets(
      padding: notch,
      bar: bar,
      keyboard: keyboard,
    );
    return DockGeometry.phoneRect(
      c,
      DockGeometry.phoneSize(film, phone, insets),
      phone,
      insets,
    );
  }

  group('size', () {
    final insets = DockGeometry.phoneInsets(padding: notch);

    test('a film takes 55 to 60 percent of the width', () {
      final s = DockGeometry.phoneSize(film, phone, insets);
      expect(s.width / phone.width, inInclusiveRange(0.55, 0.60));
      expect(s.width / s.height, closeTo(film, 0.02));
    });

    test('the two 44-point buttons fit side by side on a small phone', () {
      for (final aspect in [0.5, 9 / 16, 1.0, film, 2.6]) {
        final s = DockGeometry.phoneSize(aspect, const Size(320, 568), insets);
        expect(s.width, greaterThanOrEqualTo(88), reason: '$aspect');
        expect(s.height, greaterThanOrEqualTo(44), reason: '$aspect');
      }
    });

    test('a vertical clip is as tall as a film is wide', () {
      final wide = DockGeometry.phoneSize(film, phone, insets);
      final tall = DockGeometry.phoneSize(9 / 16, phone, insets);
      expect(tall.height, wide.width);
      expect(tall.width, lessThan(tall.height));
    });

    test('turning the phone does not resize it', () {
      expect(
        DockGeometry.phoneSize(
          film,
          phone.flipped,
          DockGeometry.phoneInsets(
            padding: const EdgeInsets.fromLTRB(59, 0, 59, 21),
          ),
        ),
        DockGeometry.phoneSize(film, phone, insets),
      );
    });

    test('a tablet gets a small player, not a share of a big screen', () {
      final s = DockGeometry.phoneSize(film, const Size(1024, 1366), insets);
      expect(s.width, DockGeometry.phoneMaxSide);
    });

    test('it shrinks into what a keyboard leaves of a landscape phone', () {
      final tight = DockGeometry.phoneInsets(padding: notch, keyboard: 220);
      final s = DockGeometry.phoneSize(film, phone.flipped, tight);
      expect(s.height, lessThanOrEqualTo(393 - 59 - 220 - 2 * gap));
      expect(s.width / s.height, closeTo(film, 0.05));
    });

    test('no room at all still gives a real box', () {
      final none = DockGeometry.phoneInsets(padding: notch, keyboard: 900);
      final s = DockGeometry.phoneSize(film, phone, none);
      expect(s.width, greaterThan(0));
      expect(s.height, greaterThan(0));
    });
  });

  group('place', () {
    test('the top corners start below the Dynamic Island', () {
      expect(at(DockCorner.topLeft).topLeft, const Offset(gap, 59 + gap));
      expect(at(DockCorner.topRight).top, 59 + gap);
      expect(at(DockCorner.topRight).right, phone.width - gap);
    });

    test('the bottom corners stay above the home indicator', () {
      expect(at(DockCorner.bottomRight).bottom, phone.height - 34 - gap);
    });

    test('above the tab bar, which already includes the indicator', () {
      expect(
        at(DockCorner.bottomRight, bar: 96).bottom,
        phone.height - 96 - gap,
      );
    });

    test('above the keyboard, whichever is taller', () {
      expect(
        at(DockCorner.bottomLeft, bar: 96, keyboard: 336).bottom,
        phone.height - 336 - gap,
      );
      expect(at(DockCorner.topLeft, keyboard: 336), at(DockCorner.topLeft));
    });
  });

  group('drag', () {
    final rest = at(DockCorner.bottomRight);

    test('leaves over a side, but not over the top or bottom', () {
      final out = DockGeometry.phoneDragged(rest, const Offset(150, 0), phone);
      expect(out.right, greaterThan(phone.width));
      final low = DockGeometry.phoneDragged(rest, const Offset(0, 900), phone);
      expect(low.bottom, phone.height);
      final high = DockGeometry.phoneDragged(
        rest,
        const Offset(0, -2000),
        phone,
      );
      expect(high.top, 0);
    });

    test('a flick off its own side throws it away', () {
      expect(
        DockGeometry.thrownOff(
          rest,
          const Offset(900, 100),
          DockCorner.bottomRight,
          phone,
        ),
        AxisDirection.right,
      );
      expect(
        DockGeometry.thrownOff(
          at(DockCorner.topLeft),
          const Offset(-900, 100),
          DockCorner.topLeft,
          phone,
        ),
        AxisDirection.left,
      );
    });

    test('a flick across the screen moves it, and does not close it', () {
      expect(
        DockGeometry.thrownOff(
          rest,
          const Offset(-1500, 0),
          DockCorner.bottomRight,
          phone,
        ),
        isNull,
      );
    });

    test('a slow or an upward release does not close it', () {
      for (final v in const [
        Offset.zero,
        Offset(300, 0),
        Offset(700, -1600),
        Offset(0, 3000),
      ]) {
        expect(
          DockGeometry.thrownOff(rest, v, DockCorner.bottomRight, phone),
          isNull,
          reason: '$v',
        );
      }
    });

    test('let go hanging well over a side, it closes without a flick', () {
      final far = rest.shift(Offset(rest.width * 0.6, 0));
      expect(
        DockGeometry.thrownOff(far, Offset.zero, DockCorner.bottomRight, phone),
        AxisDirection.right,
      );
      final bit = rest.shift(Offset(rest.width * 0.2, 0));
      expect(
        DockGeometry.thrownOff(bit, Offset.zero, DockCorner.bottomRight, phone),
        isNull,
      );
    });
  });

  group('where it exists', () {
    setUp(PlayerDock.instance.debugReset);
    tearDown(() {
      debugSetTvPlatform(false);
      PlayerDock.instance.debugReset();
    });

    test('never on a television', () {
      debugSetTvPlatform(true);
      expect(PlayerDock.supported, isFalse);
      expect(PlayerDock.onPhone, isFalse);
    });

    test(
      'the desktop keeps its own size and place',
      () {
        final dock = PlayerDock.instance;
        const area = Size(1200, 800);
        dock.phonePadding = notch;
        dock.reportBar(96);
        expect(PlayerDock.onPhone, isFalse);
        expect(
          dock.rectIn(area),
          DockGeometry.rectFor(
            DockCorner.bottomRight,
            DockGeometry.sizeFor(DockGeometry.defaultWidth, film, area),
            area,
          ),
        );
      },
      testOn: 'mac-os || linux || windows',
    );
  });
}
