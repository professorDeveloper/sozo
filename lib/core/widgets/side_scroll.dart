import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:soplay/core/system/platform_utils.dart';

/// A row that scrolls sideways, made usable with a plain mouse: an arrow at
/// each end that still has something behind it while the pointer is over the
/// row, and Shift with the wheel. The wheel alone always moves the page.
///
/// Only on a computer. Everywhere else this is exactly what [builder] returns.
class SideScroll extends StatelessWidget {
  const SideScroll({
    super.key,
    required this.builder,
    this.controller,
    this.captionHeight = 0,
    this.arrowSize = 44,
    this.arrowInset = 10,
  });

  /// For a line of chips: arrows no taller than a chip.
  const SideScroll.chips({super.key, required this.builder, this.controller})
    : captionHeight = 0,
      arrowSize = 32,
      arrowInset = 2;

  /// Builds the scroll view. It must use the controller it is given.
  final Widget Function(ScrollController? controller) builder;

  /// The row's own controller, when it has one.
  final ScrollController? controller;

  /// What the cards have under their picture, so the arrows are centred on the
  /// picture.
  final double captionHeight;
  final double arrowSize;
  final double arrowInset;

  @override
  Widget build(BuildContext context) =>
      isDesktopPlatform ? _DesktopSideScroll(row: this) : builder(controller);
}

class _DesktopSideScroll extends StatefulWidget {
  const _DesktopSideScroll({required this.row});

  final SideScroll row;

  @override
  State<_DesktopSideScroll> createState() => _DesktopSideScrollState();
}

typedef _Ends = ({bool before, bool after});

class _DesktopSideScrollState extends State<_DesktopSideScroll> {
  static const Duration _glide = Duration(milliseconds: 220);

  ScrollController? _own;
  final ValueNotifier<bool> _hover = ValueNotifier(false);
  final ValueNotifier<_Ends> _ends = ValueNotifier((
    before: false,
    after: false,
  ));

  /// Where the last arrow press is going, so quick presses add up.
  double? _target;

  ScrollController get _controller =>
      widget.row.controller ?? (_own ??= ScrollController());

  @override
  void dispose() {
    _own?.dispose();
    _hover.dispose();
    _ends.dispose();
    super.dispose();
  }

  bool _measure(ScrollMetrics metrics) {
    if (metrics.axis == Axis.horizontal && mounted) {
      _ends.value = (
        before: metrics.extentBefore > 1,
        after: metrics.extentAfter > 1,
      );
    }
    return false;
  }

  Future<void> _page(int direction) async {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    final target =
        ((_target ?? position.pixels) +
                direction * math.max(80, position.viewportDimension * 0.85))
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      position.jumpTo(target);
      return;
    }
    _target = target;
    await position.animateTo(
      target,
      duration: _glide,
      curve: Curves.easeOutCubic,
    );
    if (_target == target) _target = null;
  }

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.kind != PointerDeviceKind.mouse ||
        !HardwareKeyboard.instance.isShiftPressed ||
        !_controller.hasClients) {
      return;
    }
    // macOS turns the wheel sideways itself while Shift is held.
    final delta = event.scrollDelta.dy != 0
        ? event.scrollDelta.dy
        : event.scrollDelta.dx;
    if (delta == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (_controller.hasClients) _controller.position.pointerScroll(delta);
    });
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    return MouseRegion(
      onEnter: (_) => _hover.value = true,
      onExit: (_) => _hover.value = false,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => _measure(n.metrics),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) => _measure(n.metrics),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Listener(
                onPointerSignal: _onSignal,
                child: ScrollConfiguration(
                  // Shift with the wheel is answered above, the same way in
                  // both reading directions and on every system.
                  behavior: ScrollConfiguration.of(
                    context,
                  ).copyWith(pointerAxisModifiers: const {}),
                  child: ClipRect(
                    clipper: const _SidesOnly(),
                    child: row.builder(_controller),
                  ),
                ),
              ),
              for (final forward in const [false, true])
                PositionedDirectional(
                  start: forward ? null : row.arrowInset,
                  end: forward ? row.arrowInset : null,
                  top: 0,
                  bottom: row.captionHeight,
                  child: Center(
                    child: ListenableBuilder(
                      listenable: Listenable.merge([_hover, _ends]),
                      builder: (context, _) => SideArrow(
                        forward: forward,
                        size: row.arrowSize,
                        shown:
                            _hover.value &&
                            (forward ? _ends.value.after : _ends.value.before),
                        onPressed: () => _page(forward ? 1 : -1),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cuts the row at its ends and lets a lifted card reach above and below it.
class _SidesOnly extends CustomClipper<Rect> {
  const _SidesOnly();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, -size.height, size.width, size.height * 2);

  @override
  bool shouldReclip(_SidesOnly oldClipper) => false;
}

/// The round button at one end of something that has more to show there.
class SideArrow extends StatefulWidget {
  const SideArrow({
    super.key,
    required this.forward,
    required this.size,
    required this.shown,
    required this.onPressed,
  });

  final bool forward;
  final double size;
  final bool shown;
  final VoidCallback onPressed;

  @override
  State<SideArrow> createState() => _SideArrowState();
}

class _SideArrowState extends State<SideArrow> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final words = MaterialLocalizations.of(context);
    // Icons.chevron_* do not turn by themselves in a right-to-left language.
    final right =
        widget.forward == (Directionality.of(context) == TextDirection.ltr);
    return IgnorePointer(
      ignoring: !widget.shown,
      child: AnimatedOpacity(
        opacity: widget.shown ? 1 : 0,
        duration: const Duration(milliseconds: 110),
        child: Tooltip(
          message: widget.forward
              ? words.nextPageTooltip
              : words.previousPageTooltip,
          waitDuration: const Duration(milliseconds: 600),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _over = true),
            onExit: (_) => setState(() => _over = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onPressed,
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _over ? Colors.white : const Color(0xE6141414),
                  border: Border.all(color: const Color(0x4DFFFFFF)),
                ),
                child: Icon(
                  right
                      ? Icons.chevron_right_rounded
                      : Icons.chevron_left_rounded,
                  size: widget.size * 0.64,
                  color: _over ? Colors.black : Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
