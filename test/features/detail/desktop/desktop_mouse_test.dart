import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/playback/desktop_mouse.dart';

void main() {
  Duration ms(int v) => Duration(milliseconds: v);
  const at = Offset(400, 300);

  group('DesktopClicks', () {
    test('one click waits, then plays or pauses once', () {
      final c = DesktopClicks();
      expect(c.onClick(at, ms(0)), ClickAction.wait);
      expect(c.onHoldOver(), ClickAction.togglePlay);
      expect(c.onHoldOver(), ClickAction.none);
    });

    test('a quick double click never touches playback', () {
      final c = DesktopClicks()..onClick(at, ms(0));
      expect(c.onClick(at, ms(180)), ClickAction.fullscreen);
      expect(c.onHoldOver(), ClickAction.none);
    });

    test('a slow double click takes the pause back', () {
      final c = DesktopClicks()..onClick(at, ms(0));
      c.onHoldOver();
      expect(c.onClick(at, ms(420)), ClickAction.undoAndFullscreen);
    });

    test('two clicks far apart in time or place are two clicks', () {
      final late = DesktopClicks()..onClick(at, ms(0));
      late.onHoldOver();
      expect(late.onClick(at, ms(900)), ClickAction.wait);
      final far = DesktopClicks()..onClick(at, ms(0));
      expect(far.onClick(const Offset(700, 300), ms(100)), ClickAction.wait);
    });

    test('the third click of a triple is not a pause', () {
      final c = DesktopClicks()..onClick(at, ms(0));
      c.onClick(at, ms(120));
      expect(c.onClick(at, ms(240)), ClickAction.none);
    });
  });

  group('WheelVolume', () {
    test('a notch is one step on every system, up is louder', () {
      expect(WheelVolume().steps(-100), 1); // Windows
      expect(WheelVolume().steps(53), -1); // Linux
      expect(WheelVolume().steps(-40), 1); // macOS
    });

    test('a flick is a few steps, never the whole range', () {
      expect(WheelVolume().steps(-300), 3);
      expect(WheelVolume().steps(-4000), 3);
    });

    test('a touchpad adds up, and turning back starts over', () {
      final w = WheelVolume();
      expect([for (var i = 0; i < 6; i++) w.steps(-10)], [0, 0, 1, 0, 0, 1]);
      w.steps(-20);
      expect(w.steps(20), 0);
    });
  });

  test('what keeps the controls up', () {
    bool may({
      bool playing = true,
      bool panel = false,
      bool menu = false,
      bool on = false,
      bool drag = false,
    }) => controlsMayHide(
      playing: playing,
      panelOpen: panel,
      menuOpen: menu,
      pointerOnControls: on,
      dragging: drag,
    );
    expect(may(), isTrue);
    expect(may(playing: false), isFalse);
    expect(may(panel: true), isFalse);
    expect(may(menu: true), isFalse);
    expect(may(on: true), isFalse);
    expect(may(drag: true), isFalse);
  });

  test('a trembling mouse does not bring the controls back', () {
    expect(mouseReallyMoved(at, at), isFalse);
    expect(mouseReallyMoved(at, at + const Offset(2, 1)), isFalse);
    expect(mouseReallyMoved(at, at + const Offset(5, 0)), isTrue);
    expect(mouseReallyMoved(null, at), isTrue);
  });

  test('they go 2.5 s after the last move, and wait for a menu to close', () {
    fakeAsync((time) {
      var hidden = 0;
      var menu = false;
      final idle = ControlsIdle(
        isPlaying: () => true,
        mayHide: () => !menu,
        hide: () => hidden++,
      )..poke();
      time.elapse(ms(2000));
      idle.poke();
      time.elapse(ms(2400));
      expect(hidden, 0);
      time.elapse(ms(200));
      expect(hidden, 1);

      menu = true;
      idle.poke();
      time.elapse(const Duration(seconds: 20));
      expect(hidden, 1);
      menu = false;
      time.elapse(ms(2500));
      expect(hidden, 2);
      idle.cancel();
    });
  });
}
