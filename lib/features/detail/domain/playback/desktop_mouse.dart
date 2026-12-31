import 'dart:async';
import 'dart:ui';

/// What a click on the picture asks for.
enum ClickAction {
  /// Hold it: a second click may still turn it into a double click.
  wait,
  togglePlay,
  fullscreen,

  /// The second click came after the first had already paused: take that back,
  /// then go full screen.
  undoAndFullscreen,
  none,
}

/// Single click against double click, without the picture pausing first.
///
/// The first click is held for [hold]. A quick double click lands inside it
/// and never touches playback; a slow one, up to the system's own
/// [doubleClick] window, finds the pause already made and undoes it.
class DesktopClicks {
  static const Duration hold = Duration(milliseconds: 240);
  static const Duration doubleClick = Duration(milliseconds: 500);
  static const double slop = 24;

  Offset? _at;
  Duration _when = Duration.zero;
  bool _fired = false;
  Duration? _doubledAt;

  ClickAction onClick(Offset at, Duration now) {
    final doubled = _doubledAt;
    if (doubled != null && now - doubled < hold) return ClickAction.none;
    _doubledAt = null;
    final first = _at;
    if (first != null &&
        now - _when <= doubleClick &&
        (at - first).distance <= slop) {
      final fired = _fired;
      reset();
      _doubledAt = now;
      return fired ? ClickAction.undoAndFullscreen : ClickAction.fullscreen;
    }
    _at = at;
    _when = now;
    _fired = false;
    return ClickAction.wait;
  }

  /// The hold ran out with no second click.
  ClickAction onHoldOver() {
    if (_at == null || _fired) return ClickAction.none;
    _fired = true;
    return ClickAction.togglePlay;
  }

  void reset() {
    _at = null;
    _fired = false;
    _doubledAt = null;
  }
}

/// Volume steps out of wheel travel. Windows sends 100 a notch, Linux about
/// 50, macOS 40 and up; a touchpad sends a stream of small ones, which add up
/// to a step.
class WheelVolume {
  static const double step = 0.05;
  static const double _notch = 30;

  double _rest = 0;

  /// Whole steps for [dy], louder is positive.
  int steps(double dy) {
    if (dy == 0) return 0;
    if (dy.abs() >= _notch) {
      _rest = 0;
      final n = (dy.abs() / 100).round().clamp(1, 3);
      return dy < 0 ? n : -n;
    }
    if (_rest.sign != dy.sign) _rest = 0;
    _rest += dy;
    final n = (_rest.abs() / _notch).floor();
    if (n == 0) return 0;
    final louder = _rest < 0;
    _rest -= _rest.sign * n * _notch;
    return louder ? n : -n;
  }
}

/// Whether the controls and the pointer may go now.
bool controlsMayHide({
  required bool playing,
  required bool panelOpen,
  required bool menuOpen,
  required bool pointerOnControls,
  required bool dragging,
}) => playing && !panelOpen && !menuOpen && !pointerOnControls && !dragging;

/// A hidden pointer wakes on a real move only: Windows repeats the last
/// position after a layout change, and a mouse on a desk trembles.
bool mouseReallyMoved(Offset? restedAt, Offset now) =>
    restedAt == null || (now - restedAt).distance >= 4;

/// Hides the controls once the mouse has been still for [after].
class ControlsIdle {
  ControlsIdle({
    required this.isPlaying,
    required this.mayHide,
    required this.hide,
    this.after = const Duration(milliseconds: 2500),
  });

  final bool Function() isPlaying;
  final bool Function() mayHide;
  final void Function() hide;
  final Duration after;

  Timer? _timer;

  void poke() {
    _timer?.cancel();
    _timer = Timer(after, _check);
  }

  void _check() {
    if (mayHide()) {
      hide();
    } else if (isPlaying()) {
      // Something holds them up; look again once it had time to go.
      poke();
    }
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }
}
