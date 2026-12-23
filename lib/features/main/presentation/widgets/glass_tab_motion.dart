import 'dart:math' as math;

import 'package:flutter/physics.dart';

/// How the glass tab bar moves, with nothing about ticks, gestures or paint:
/// `GlassTabBar` owns those, feeds this the finger and the clock, and reads
/// [lens], [press] and [jelly] back to draw itself.
///
/// Three springs, each a SwiftUI one:
///
/// * **The lens** — where the selection stands, in tab widths (tab `i`'s
///   centre is `i`). Under a finger it follows on [interactive]; let go after
///   a drag it lands on its tab on [bouncy], the one overshoot the bar is
///   allowed; sent by a tap, or by the shell changing tab, it goes on
///   [snappy].
/// * **The press** — 0 at rest, 1 under a finger: the bar grows a little,
///   the selection turns from a fill in the bar into a clear lens standing
///   out of it, and the glyphs near it are magnified. [snappy] both ways.
/// * **The jelly** — how far the lens is drawn out along its way, from its
///   speed: longer and thinner the faster it goes, and when it stops the
///   spring under it squashes it once the other way before it settles — the
///   drop of liquid the lens is.
///
/// Positions are in tab order, not on the screen: in Arabic tab 0 is the
/// rightmost, and the bar mirrors them as it draws ([GlassTabBar]'s
/// geometry). A speed handed in here is along the tabs, too.
///
/// Every spring is moved through the frame in steps small enough that the
/// stiffest stays stable, so a stalled frame lands everything where it would
/// have been, not somewhere it never was. When the phone asks for less
/// motion ([still]) nothing springs: every value is put where it is going,
/// and the lens is never drawn out.
class GlassTabMotion {
  GlassTabMotion({required int index, required this.count})
    : _lens = _value(index.toDouble()),
      _target = index;

  /// How many tabs the bar holds.
  final int count;

  /// One tab's width, in points: the jelly is a speed in points, not tabs.
  double pitch = 86;

  /// The phone asks for less motion.
  bool still = false;

  /// A control answering a finger: a lens landing on its tab after a tap.
  /// A small overshoot. (`.snappy`)
  static final SpringDescription snappy =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 300),
        bounce: 0.15,
      );

  /// Something held under a finger, following it: stiff enough to keep up
  /// with a brisk drag, with the faintest give, so the lens reads as held
  /// rather than glued. (`.interactiveSpring`)
  static final SpringDescription interactive =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 150),
        bounce: 0.14,
      );

  /// The one thing on the bar allowed to bounce: the lens let go after a
  /// drag. (`.bouncy`)
  static final SpringDescription bouncy =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 500),
        bounce: 0.3,
      );

  /// The jelly: a squash-and-stretch spring under a third critically damped,
  /// so the lens wobbles once when it stops and is still.
  static final SpringDescription jellySpring =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 280),
        bounce: 0.5,
      );

  /// The speed, in points a second, at which the lens is drawn out by the
  /// whole of [maxJelly]; and that most.
  static const double jellySpeed = 2200;
  static const double maxJelly = 0.4;

  /// How far past the first and last tab a finger may pull the lens, in tab
  /// widths, before it stops following.
  static const double overpull = 0.16;

  /// Faster than this along the bar when the finger lifts, in points a
  /// second, and the release is a flick: it carries one tab further than the
  /// finger reached, never more — a flick says "that way", not "how far".
  static const double flickSpeed = 700;

  static final _Spring _snappy = _Spring(snappy);
  static final _Spring _interactive = _Spring(interactive);
  static final _Spring _bouncy = _Spring(bouncy);
  static final _Spring _jellySpring = _Spring(jellySpring);

  /// A value of the bar's, at rest a little sooner than a general spring:
  /// the speed it was tuned to stop the clock at.
  static _SpringValue _value(double x) => _SpringValue(x, restSpeed: 0.02);

  final _SpringValue _lens;
  final _SpringValue _press = _value(0);
  final _SpringValue _jelly = _value(0);

  _Spring _lensSpring = _snappy;
  double _pressTo = 0;
  int _target;

  /// Whether a finger is on the bar.
  bool get held => _pressTo > 0;

  /// The lens's centre, in tab widths.
  double get lens => _lens.x;

  /// 0 at rest, 1 under a finger.
  double get press => _press.x;

  /// How far the lens is drawn out, 0 to [maxJelly] (and a little under 0 as
  /// it squashes back).
  double get jelly => still ? 0 : _jelly.x;

  /// The tab the lens is going to, or was last sent to.
  int get target => _target;

  int _clampTab(int i) => i.clamp(0, count - 1);

  // ── A finger ───────────────────────────────────────────────────────────

  /// A finger lands on the bar at [at] (a tab's centre is its index): the
  /// glass answers the touch at once — the lens swells and starts for it.
  void touch(double at) {
    _pressTo = 1;
    _follow(at);
  }

  /// The finger, held, is now at [at].
  void drag(double at) => _follow(at);

  void _follow(double at) {
    _lensSpring = _interactive;
    _lens.to = at.clamp(-overpull, count - 1 + overpull);
  }

  /// The tab the finger is over.
  int under(double at) => _clampTab(at.round());

  /// The finger lifts at [at], moving [speed] points a second along the tabs
  /// ([dragged] when it travelled): the lens lands on the tab it was over, or
  /// one further on a flick, and that tab is returned.
  int release(double at, {double speed = 0, required bool dragged}) {
    var chosen = under(at);
    if (dragged && speed.abs() >= flickSpeed) {
      chosen = _clampTab(chosen + speed.sign.toInt());
    }
    _pressTo = 0;
    _target = chosen;
    _lensSpring = dragged ? _bouncy : _snappy;
    _lens.to = chosen.toDouble();
    return chosen;
  }

  /// The finger was taken away without choosing — a gesture claimed by
  /// something else: the lens goes back to the tab that is showing.
  void cancel() {
    _pressTo = 0;
    _lensSpring = _snappy;
    _lens.to = _target.toDouble();
  }

  /// The shell changed the tab — by a tap here, by back, by anything: the
  /// lens goes to it from wherever it is, at whatever speed it has.
  void select(int index) {
    _target = index;
    if (held) return;
    _lensSpring = _snappy;
    _lens.to = index.toDouble();
  }

  // ── The clock ──────────────────────────────────────────────────────────

  /// Moves everything through [dt] seconds.
  void advance(double dt) {
    if (still) {
      settle();
      return;
    }
    dt = dt.clamp(0, 1);
    while (dt > 0) {
      final step = math.min(dt, 1 / 240);
      _step(step);
      dt -= step;
    }
  }

  void _step(double dt) {
    _lensSpring.pull(_lens, dt);
    _snappy.pull(_press..to = _pressTo, dt);
    // Drawn out by the lens's speed.
    _jellySpring.pull(
      _jelly..to = (_lens.v.abs() * pitch / jellySpeed).clamp(0.0, maxJelly),
      dt,
    );
  }

  /// Whether everything is near enough where it is going, and still enough,
  /// to be [settle]d — a finger held still on the bar included: the clock
  /// stops until it moves again.
  bool get atRest =>
      _lens.resting &&
      _press.resting &&
      _jelly.x.abs() < 0.002 &&
      _jelly.v.abs() < 0.05;

  /// Everything exactly where it is going, and still.
  void settle() {
    _lens.snap();
    _press
      ..to = _pressTo
      ..snap();
    _jelly
      ..to = 0
      ..snap();
  }
}

/// A framework spring stepped by hand, a small `dt` at a time: for motion a
/// finger keeps restarting, where a tween would start again from rest each
/// time — the spring carries on from where its value is and how fast it
/// goes.
class _Spring {
  _Spring(SpringDescription spring)
    : stiffness = spring.stiffness,
      drag = spring.damping,
      mass = spring.mass;

  final double stiffness;
  final double drag;
  final double mass;

  /// Moves [value] [dt] seconds towards its target, semi-implicitly: the
  /// speed first, then the place from it, which keeps a stiff spring from
  /// gaining energy.
  void pull(_SpringValue value, double dt) {
    value.v += (stiffness * (value.to - value.x) - drag * value.v) / mass * dt;
    value.x += value.v * dt;
  }
}

/// One sprung number: where it is, how fast it goes, where it is going.
class _SpringValue {
  _SpringValue(this.x, {required this.restSpeed}) : to = x;

  double x;
  double v = 0;
  double to;

  /// How slow it must be going, as well as near enough, to count as
  /// [resting].
  final double restSpeed;

  bool get resting => (x - to).abs() < 0.001 && v.abs() < restSpeed;

  /// Puts it where it is going, still.
  void snap() {
    x = to;
    v = 0;
  }
}
