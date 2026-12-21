import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';

import 'package:soplay/core/glass/glass_power.dart';

/// Snow over [child], for winter mode.
///
/// It takes no touches and is drawn at thirty frames a second in its own
/// layer. It stops, rather than slows, whenever it would cost someone
/// something: Reduce Motion, a weak phone or one in Battery Saver, the app in
/// the background, and wherever [enabled] is false (the player, the reader).
class Snowfall extends StatefulWidget {
  const Snowfall({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  State<Snowfall> createState() => _SnowfallState();
}

class _SnowfallState extends State<Snowfall> with WidgetsBindingObserver {
  static const Duration _frame = Duration(milliseconds: 33);

  final ValueNotifier<double> _seconds = ValueNotifier(0);
  Timer? _timer;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _seconds.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible = state == AppLifecycleState.resumed;
    if (visible != _visible) setState(() => _visible = visible);
  }

  /// A timer, not a ticker: a ticker asks for a frame on every vsync, which on
  /// a 120 Hz phone is four times the frames the snow is drawn at.
  void _run(bool on) {
    if (!on) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(
        _frame,
        (_) => _seconds.value += _frame.inMilliseconds / 1000,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final on =
        widget.enabled &&
        _visible &&
        !MediaQuery.disableAnimationsOf(context) &&
        !GlassPower.reducesEffectsAt(context);
    _run(on);
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (on)
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(painter: SnowPainter(_seconds)),
            ),
          ),
      ],
    );
  }
}

/// Where every flake is follows from the time alone, so nothing is stored or
/// stepped per frame. Three depths, each one draw call.
class SnowPainter extends CustomPainter {
  SnowPainter(this.seconds) : super(repaint: seconds);

  final ValueNotifier<double> seconds;

  /// Width in points, fall in points a second, opacity, share of the flakes.
  static const List<(double, double, double, double)> _depths = [
    (2.0, 22, 0.35, 0.5),
    (3.2, 34, 0.50, 0.32),
    (4.6, 48, 0.65, 0.18),
  ];

  static int countFor(Size size) =>
      (size.width * size.height / 7000).round().clamp(20, 90);

  static final List<double> _noise = () {
    final random = math.Random(24);
    return List<double>.generate(90 * 4, (_) => random.nextDouble());
  }();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = seconds.value;
    final count = countFor(size);
    var flake = 0;
    for (final (width, fall, opacity, share) in _depths) {
      final here = (count * share).round();
      final points = Float32List(here * 2);
      for (var i = 0; i < here; i++, flake++) {
        final at = (flake * 4) % _noise.length;
        final speed = fall * (0.75 + _noise[at + 2] * 0.5);
        final span = size.height + width * 2;
        points[i * 2] =
            _noise[at] * size.width +
            math.sin(t * (0.4 + _noise[at + 3] * 0.5) + at) * 14;
        points[i * 2 + 1] = (_noise[at + 1] * span + t * speed) % span - width;
      }
      canvas.drawRawPoints(
        PointMode.points,
        points,
        Paint()
          ..color = Colors.white.withValues(alpha: opacity)
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(SnowPainter old) => old.seconds != seconds;
}
