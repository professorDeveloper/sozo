import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/glass/glass_power.dart';

import 'new_year.dart';

/// Fireworks over [child], once, on the night of 31 December.
///
/// They wait while [enabled] is false (the player, the reader) and take no
/// touches. Under Reduce Motion only the greeting is shown.
class Fireworks extends StatefulWidget {
  const Fireworks({
    super.key,
    required this.enabled,
    required this.child,
    this.clock = DateTime.now,
  });

  final bool enabled;
  final Widget child;
  final DateTime Function() clock;

  static const String shownKey = 'new_year_fireworks';
  static const double seconds = 10;

  @override
  State<Fireworks> createState() => _FireworksState();
}

class _FireworksState extends State<Fireworks> with WidgetsBindingObserver {
  static const Duration _frame = Duration(milliseconds: 33);

  final ValueNotifier<double> _seconds = ValueNotifier(0);
  Timer? _timer;
  bool _showing = false;

  static Box? get _box => Hive.isBoxOpen(AppConstants.settingsBox)
      ? Hive.box(AppConstants.settingsBox)
      : null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _consider();
  }

  @override
  void didUpdateWidget(Fireworks old) {
    super.didUpdateWidget(old);
    _consider();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    setState(_consider);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _seconds.dispose();
    super.dispose();
  }

  void _consider() {
    if (_showing) {
      // Someone started watching something.
      if (!widget.enabled) _stop();
      return;
    }
    final now = widget.clock();
    final year = NewYear.nightOf(now);
    final box = _box;
    if (year == null || box == null || !widget.enabled) return;
    if (box.get(Fireworks.shownKey) == year) return;
    unawaited(box.put(Fireworks.shownKey, year));
    _showing = true;
    _seconds.value = 0;
    // A timer rather than a ticker, for the reason the snow uses one.
    _timer = Timer.periodic(_frame, (_) {
      _seconds.value += _frame.inMilliseconds / 1000;
      if (_seconds.value >= Fireworks.seconds) setState(_stop);
    });
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    _showing = false;
  }

  @override
  Widget build(BuildContext context) {
    final still =
        MediaQuery.disableAnimationsOf(context) ||
        GlassPower.reducesEffectsAt(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_showing)
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: still ? null : FireworksPainter(_seconds),
                child: Center(child: _Greeting(seconds: _seconds)),
              ),
            ),
          ),
      ],
    );
  }
}

class _Greeting extends StatelessWidget {
  const _Greeting({required this.seconds});

  final ValueNotifier<double> seconds;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: seconds,
    builder: (_, child) => Opacity(
      opacity: math
          .min(seconds.value - 0.6, (Fireworks.seconds - seconds.value) / 1.5)
          .clamp(0.0, 1.0),
      child: child,
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Text(
        'home.happy_new_year'.tr(),
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 32,
          fontWeight: FontWeight.w900,
          decoration: TextDecoration.none,
          shadows: [Shadow(color: Colors.black, blurRadius: 18)],
        ),
      ),
    ),
  );
}

/// Like the snow, every spark follows from the time alone.
class FireworksPainter extends CustomPainter {
  FireworksPainter(this.seconds) : super(repaint: seconds);

  final ValueNotifier<double> seconds;

  static const double _rise = 0.8;
  static const double _burn = 1.9;
  static const int _sparks = 72;

  /// Launch second, place across, height of the burst, reach, colour.
  static const List<(double, double, double, double, Color)> _shells = [
    (0.0, 0.30, 0.28, 0.34, Color(0xFFFFD54F)),
    (0.7, 0.72, 0.20, 0.30, Color(0xFFFF6E6E)),
    (1.6, 0.50, 0.38, 0.38, Color(0xFF7FD8FF)),
    (2.5, 0.20, 0.18, 0.28, Color(0xFFB388FF)),
    (3.0, 0.82, 0.34, 0.34, Color(0xFF8CFFB0)),
    (4.0, 0.42, 0.22, 0.36, Color(0xFFFF9E57)),
    (4.8, 0.66, 0.30, 0.30, Color(0xFFFFD54F)),
    (5.5, 0.26, 0.36, 0.34, Color(0xFFFF7FC0)),
    (6.2, 0.78, 0.18, 0.32, Color(0xFF7FD8FF)),
    (6.8, 0.50, 0.26, 0.42, Color(0xFFFFFFFF)),
  ];

  static final List<double> _noise = () {
    final random = math.Random(31);
    return List<double>.generate(_sparks * 2, (_) => random.nextDouble());
  }();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final reach = math.min(size.width, size.height);
    for (final (at, x, y, radius, color) in _shells) {
      final t = seconds.value - at;
      if (t < 0 || t > _rise + _burn) continue;
      final top = Offset(size.width * x, size.height * y);
      if (t < _rise) {
        final up = Curves.easeOut.transform(t / _rise);
        final from = Offset(top.dx, size.height);
        canvas.drawLine(
          Offset.lerp(from, top, math.max(0, up - 0.06))!,
          Offset.lerp(from, top, up)!,
          Paint()
            ..color = color.withValues(alpha: 0.8)
            ..strokeWidth = 2.5
            ..strokeCap = StrokeCap.round,
        );
        continue;
      }
      final burst = (t - _rise) / _burn;
      final spread = Curves.easeOutCubic.transform(burst) * radius * reach;
      final fall = burst * burst * reach * 0.16;
      // Each spark is a short streak pointing away from the burst.
      final streaks = Float32List(_sparks * 4);
      final tail = 0.16 * (1 - burst);
      for (var i = 0; i < _sparks; i++) {
        final angle = (i + _noise[i * 2]) / _sparks * math.pi * 2;
        final far = spread * (0.35 + _noise[i * 2 + 1] * 0.65);
        final (dx, dy) = (math.cos(angle) * far, math.sin(angle) * far);
        streaks[i * 4] = top.dx + dx * (1 - tail);
        streaks[i * 4 + 1] = top.dy + dy * (1 - tail) + fall * (1 - tail);
        streaks[i * 4 + 2] = top.dx + dx;
        streaks[i * 4 + 3] = top.dy + dy + fall;
      }
      canvas.drawRawPoints(
        PointMode.lines,
        streaks,
        Paint()
          ..color = color.withValues(alpha: 1 - burst * burst)
          ..strokeWidth = 3.6 - burst * 1.4
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(FireworksPainter old) => old.seconds != seconds;
}
