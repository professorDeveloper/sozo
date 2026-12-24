import 'package:flutter/material.dart';
import 'package:soplay/core/theme/app_colors.dart';

/// A thin strip over the seek bar, brighter where reactions cluster.
class ReactionHeatmap extends StatelessWidget {
  const ReactionHeatmap({super.key, required this.bins});

  /// 0..1 per slice of the episode; see [ReactionTimeline.heatmap].
  final List<double> bins;

  @override
  Widget build(BuildContext context) {
    if (bins.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: CustomPaint(
        painter: _HeatmapPainter(
          bins,
          AppColors.primary,
          Directionality.of(context),
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _HeatmapPainter extends CustomPainter {
  _HeatmapPainter(this.bins, this.color, this.textDirection);

  final List<double> bins;
  final Color color;

  /// The seek bar under the strip mirrors in RTL, so the bins have to mirror
  /// with it; otherwise the earliest reactions sit at the end of the episode.
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / bins.length;
    final rtl = textDirection == TextDirection.rtl;
    final paint = Paint();
    for (var i = 0; i < bins.length; i++) {
      final v = bins[i];
      if (v <= 0.04) continue;
      paint.color = color.withValues(alpha: 0.25 + 0.75 * v);
      final h = size.height * (0.4 + 0.6 * v);
      final x = rtl ? size.width - (i + 1) * w : i * w;
      canvas.drawRect(Rect.fromLTWH(x, size.height - h, w + 0.5, h), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _HeatmapPainter old) =>
      !identical(old.bins, bins) ||
      old.color != color ||
      old.textDirection != textDirection;
}
