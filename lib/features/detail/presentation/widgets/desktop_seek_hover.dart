import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';

/// Where on the bar a pointer at [x] is, 0 to 1. Right to left the bar fills
/// from the right.
double seekFractionAt(
  double x, {
  required double width,
  required double inset,
  bool rtl = false,
}) {
  final track = width - inset * 2;
  if (track <= 0) return 0;
  final f = ((x - inset) / track).clamp(0.0, 1.0);
  return rtl ? 1 - f : f;
}

/// Shows [card] above the seek bar for the place the mouse rests on, without a
/// click. A move rebuilds the card only, never the bar.
class DesktopSeekHover extends StatefulWidget {
  const DesktopSeekHover({
    super.key,
    required this.enabled,
    required this.total,
    required this.cardWidth,
    required this.card,
    required this.child,
    this.inset = 16,
  });

  /// Off while the thumb is dragged: the drag has a card of its own.
  final bool enabled;
  final Duration total;
  final double cardWidth;
  final Widget Function(Duration at, double caretX) card;
  final Widget child;
  final double inset;

  @override
  State<DesktopSeekHover> createState() => _DesktopSeekHoverState();
}

class _DesktopSeekHoverState extends State<DesktopSeekHover> {
  final ValueNotifier<double?> _x = ValueNotifier(null);

  @override
  void dispose() {
    _x.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(
      builder: (context, box) => Stack(
        clipBehavior: Clip.none,
        children: [
          MouseRegion(
            opaque: false,
            onHover: (e) {
              if (e.kind == PointerDeviceKind.mouse) {
                _x.value = e.localPosition.dx;
              }
            },
            onExit: (_) => _x.value = null,
            child: widget.child,
          ),
          if (widget.enabled && widget.total > Duration.zero)
            ValueListenableBuilder<double?>(
              valueListenable: _x,
              builder: (_, x, _) {
                if (x == null) return const SizedBox.shrink();
                final fraction = seekFractionAt(
                  x,
                  width: box.maxWidth,
                  inset: widget.inset,
                  rtl: rtl,
                );
                final at = x.clamp(
                  widget.inset,
                  (box.maxWidth - widget.inset).clamp(
                    widget.inset,
                    double.infinity,
                  ),
                );
                final left = (at - widget.cardWidth / 2).clamp(
                  8.0,
                  (box.maxWidth - widget.cardWidth - 8).clamp(
                    8.0,
                    double.infinity,
                  ),
                );
                return Positioned(
                  left: left,
                  bottom: 40,
                  child: IgnorePointer(
                    child: widget.card(widget.total * fraction, at - left),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
