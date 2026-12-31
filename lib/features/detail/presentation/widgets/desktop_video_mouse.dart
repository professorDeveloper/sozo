import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:soplay/features/detail/domain/playback/desktop_mouse.dart';

/// The mouse over the desktop player: click, double click, wheel, right click,
/// a drag that moves the window, and the pointer that hides with the controls.
///
/// Wraps the whole player. The buttons inside win their own clicks, and are not
/// held back: there is no double-tap recogniser here, which would have made
/// every one of them wait 300 ms.
class DesktopVideoMouse extends StatefulWidget {
  const DesktopVideoMouse({
    super.key,
    required this.child,
    required this.onTogglePlay,
    required this.onDoubleClick,
    required this.onMove,
    required this.onLeave,
    this.controlsShown = true,
    this.hidePointer = false,
    this.onClickInstead,
    this.onTouchTap,
    this.onVolumeSteps,
    this.onMenu,
    this.onDragWindow,
    this.onHoldStart,
    this.onHoldEnd,
  });

  final Widget child;
  final VoidCallback onTogglePlay;
  final VoidCallback onDoubleClick;

  /// The mouse moved over the player, for real.
  final VoidCallback onMove;
  final VoidCallback onLeave;
  final bool controlsShown;
  final bool hidePointer;

  /// Takes a click before it counts as play or pause: closing a panel, the
  /// lock pill. Returns whether it did.
  final bool Function()? onClickInstead;

  /// A finger on a touch screen, which has no hover to bring the controls up.
  final VoidCallback? onTouchTap;

  /// Null while the wheel belongs to something else.
  final ValueChanged<int>? onVolumeSteps;
  final ValueChanged<Offset>? onMenu;
  final VoidCallback? onDragWindow;

  /// The button held down on the picture: faster for as long as it is.
  final GestureLongPressStartCallback? onHoldStart;
  final GestureLongPressEndCallback? onHoldEnd;

  @override
  State<DesktopVideoMouse> createState() => _DesktopVideoMouseState();
}

class _DesktopVideoMouseState extends State<DesktopVideoMouse> {
  final DesktopClicks _clicks = DesktopClicks();
  final WheelVolume _wheel = WheelVolume();
  final Stopwatch _clock = Stopwatch()..start();
  Timer? _hold;
  Offset? _last;
  Offset? _restedAt;
  PointerDeviceKind _kind = PointerDeviceKind.mouse;

  @override
  void didUpdateWidget(DesktopVideoMouse old) {
    super.didUpdateWidget(old);
    if (old.controlsShown && !widget.controlsShown) _restedAt = _last;
  }

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  void _onTap(Offset at) {
    if (_kind == PointerDeviceKind.touch && widget.onTouchTap != null) {
      if (widget.onClickInstead?.call() ?? false) return;
      widget.onTouchTap!();
      return;
    }
    if (widget.onClickInstead?.call() ?? false) {
      _hold?.cancel();
      _clicks.reset();
      return;
    }
    switch (_clicks.onClick(at, _clock.elapsed)) {
      case ClickAction.wait:
        _hold?.cancel();
        _hold = Timer(DesktopClicks.hold, () {
          if (mounted && _clicks.onHoldOver() == ClickAction.togglePlay) {
            widget.onTogglePlay();
          }
        });
      case ClickAction.fullscreen:
        _hold?.cancel();
        widget.onDoubleClick();
      case ClickAction.undoAndFullscreen:
        widget.onTogglePlay();
        widget.onDoubleClick();
      case ClickAction.togglePlay:
      case ClickAction.none:
        break;
    }
  }

  void _onHover(PointerHoverEvent e) {
    _last = e.position;
    if (!widget.controlsShown && !mouseReallyMoved(_restedAt, e.position)) {
      return;
    }
    widget.onMove();
  }

  void _volume(double dy) {
    final steps = _wheel.steps(dy);
    if (steps != 0) widget.onVolumeSteps?.call(steps);
  }

  void _onSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || widget.onVolumeSteps == null) return;
    // Through the resolver, so a list inside that scrolls keeps its wheel.
    GestureBinding.instance.pointerSignalResolver.register(
      e,
      (e) => _volume((e as PointerScrollEvent).scrollDelta.dy),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.hidePointer ? SystemMouseCursors.none : MouseCursor.defer,
      onHover: _onHover,
      onExit: (_) => widget.onLeave(),
      child: Listener(
        onPointerDown: (e) => _kind = e.kind,
        onPointerSignal: _onSignal,
        onPointerPanZoomUpdate: (e) {
          final d = e.panDelta;
          if (widget.onVolumeSteps == null ||
              (e.scale - 1).abs() > 0.02 ||
              d.dx.abs() > d.dy.abs()) {
            return;
          }
          _volume(d.dy);
        },
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            TapGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  TapGestureRecognizer.new,
                  (tap) => tap
                    ..onTapUp = ((d) => _onTap(d.globalPosition))
                    ..onSecondaryTapUp = widget.onMenu == null
                        ? null
                        : (d) => widget.onMenu!(d.globalPosition),
                ),
            if (widget.onHoldEnd != null)
              LongPressGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    LongPressGestureRecognizer
                  >(
                    () => LongPressGestureRecognizer(
                      supportedDevices: const {PointerDeviceKind.mouse},
                      allowedButtonsFilter: (b) => b == kPrimaryButton,
                    ),
                    (hold) => hold
                      ..onLongPressStart = ((d) => widget.onHoldStart?.call(d))
                      ..onLongPressEnd = ((d) => widget.onHoldEnd?.call(d)),
                  ),
            // Mouse only: a finger's drag is the page's own.
            _WindowDrag: GestureRecognizerFactoryWithHandlers<_WindowDrag>(
              _WindowDrag.new,
              (drag) => drag
                ..onStart = widget.onDragWindow == null
                    ? null
                    : (_) => widget.onDragWindow!(),
            ),
          },
          child: widget.child,
        ),
      ),
    );
  }
}

/// A drag with the main button, once it is clearly one: the framework calls a
/// mouse drag after 2 px, and a click that slips that far is still a click.
class _WindowDrag extends PanGestureRecognizer {
  _WindowDrag()
    : super(
        supportedDevices: const {PointerDeviceKind.mouse},
        allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
      );

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => globalDistanceMoved.abs() > 8;
}
