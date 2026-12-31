import 'dart:math' as math;
import 'dart:ui';

/// Where the always-on-top mini player opens.
///
/// [saved] is where the viewer last left it, null the first time. Its width
/// is kept and the height follows [aspect]; the corner it leaned to stays put,
/// so a wider film does not walk away from the edge of the screen. A place on
/// a monitor that is gone falls back to the bottom right of [home].
Rect miniWindowPlace({
  required double aspect,
  required Rect? home,
  Rect? saved,
  List<Rect> displays = const [],
  double width = 426,
  double minWidth = 240,
  double margin = 24,
}) {
  Rect sized(double w) =>
      Offset.zero & Size(w, math.max(1, (w / aspect).roundToDouble()));

  if (saved != null && saved.width > 0 && saved.height > 0) {
    final host = displays.where((d) => d.contains(saved.center)).firstOrNull;
    if (host != null) {
      final box = sized(
        saved.width.clamp(minWidth, math.max(minWidth, host.width * 0.6)),
      );
      final left = saved.center.dx > host.center.dx
          ? saved.right - box.width
          : saved.left;
      final top = saved.center.dy > host.center.dy
          ? saved.bottom - box.height
          : saved.top;
      return Offset(
            left.clamp(host.left, math.max(host.left, host.right - box.width)),
            top.clamp(host.top, math.max(host.top, host.bottom - box.height)),
          ) &
          box.size;
    }
  }
  final box = sized(width);
  if (home == null) return box;
  return Offset(
        home.right - box.width - margin,
        home.bottom - box.height - margin,
      ) &
      box.size;
}

/// Whether switching to another app shrinks a playing film into the floating
/// window. Not with [dialogOpen], when the "other app" is our own file picker;
/// not when the viewer keeps the window on top anyway; and not in full screen
/// beside a second monitor, where the film has a screen to itself.
bool floatsWhenLeaving({
  required bool playing,
  required bool casting,
  required bool dialogOpen,
  required bool pinned,
  required bool closing,
  required bool fullscreen,
  required int displays,
}) =>
    playing &&
    !casting &&
    !dialogOpen &&
    !pinned &&
    !closing &&
    !(fullscreen && displays > 1);
