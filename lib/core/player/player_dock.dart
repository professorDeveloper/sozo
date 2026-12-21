import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/features/detail/domain/entities/player_args.dart';

enum DockCorner { topLeft, topRight, bottomLeft, bottomRight }

/// Where the corner player sits, as plain arithmetic so it can be tested
/// without a window.
class DockGeometry {
  DockGeometry._();

  /// Gap between the player and the edge of the app's content area.
  static const double margin = 16;
  static const double minWidth = 240;
  static const double defaultWidth = 400;

  /// Past this share of the window the "mini" player covers the very page it
  /// exists to leave usable.
  static const double maxShare = 0.6;

  /// How far ahead a release is projected along its fling, in seconds: a
  /// flick toward a corner lands there even when let go of mid-window.
  static const double flingLookahead = 0.12;

  static double clampAspect(double a) =>
      a.isFinite && a > 0 ? a.clamp(0.5, 2.6).toDouble() : 16 / 9;

  /// The player's size for a wanted [width] at [aspect], kept between
  /// [minWidth] and [maxShare] of [area] and never taller than the area.
  static Size sizeFor(double width, double aspect, Size area) {
    final a = clampAspect(aspect);
    final maxW = math.max(
      minWidth,
      math.min(area.width * maxShare, (area.height - 2 * margin) * a),
    );
    final w = (width.isFinite ? width : defaultWidth)
        .clamp(minWidth, maxW)
        .toDouble();
    return Size(w, (w / a).roundToDouble());
  }

  static Rect rectFor(DockCorner c, Size size, Size area) {
    final left = c == DockCorner.topLeft || c == DockCorner.bottomLeft;
    final top = c == DockCorner.topLeft || c == DockCorner.topRight;
    return Rect.fromLTWH(
      left ? margin : area.width - size.width - margin,
      top ? margin : area.height - size.height - margin,
      size.width,
      size.height,
    );
  }

  /// [rect] moved by [offset] but kept wholly inside [area], so a drag can not
  /// lose the player past the edge of the window.
  static Rect dragged(Rect rect, Offset offset, Size area) {
    final r = rect.shift(offset);
    final maxLeft = math.max(0.0, area.width - r.width);
    final maxTop = math.max(0.0, area.height - r.height);
    return Rect.fromLTWH(
      r.left.clamp(0.0, maxLeft),
      r.top.clamp(0.0, maxTop),
      r.width,
      r.height,
    );
  }

  /// The corner a release snaps to: whichever quarter of the window the
  /// player's centre would be in a moment later at the release [velocity].
  static DockCorner nearest(Rect rect, Offset velocity, Size area) {
    final c = rect.center + velocity * flingLookahead;
    final left = c.dx < area.width / 2;
    final top = c.dy < area.height / 2;
    if (top) return left ? DockCorner.topLeft : DockCorner.topRight;
    return left ? DockCorner.bottomLeft : DockCorner.bottomRight;
  }

  /// The grips sit on the edges facing the middle of the window: dragging
  /// one away from the docked corner grows the player, toward it shrinks it.
  /// The box keeps the picture's shape, so a vertical pull is converted to
  /// width through [aspect], and of the two axes the larger pull wins.
  static double resized(
    double width,
    Offset delta,
    DockCorner c,
    double aspect,
  ) {
    final left = c == DockCorner.topLeft || c == DockCorner.bottomLeft;
    final top = c == DockCorner.topLeft || c == DockCorner.topRight;
    final growX = left ? delta.dx : -delta.dx;
    final growY = (top ? delta.dy : -delta.dy) * clampAspect(aspect);
    return width + (growX.abs() >= growY.abs() ? growX : growY);
  }

  // ── phones ────────────────────────────────────────────────────────────────

  static const double phoneMargin = 12;

  /// Of the screen's short side, so the player keeps its size while the phone
  /// turns between the full player's landscape and the app's portrait.
  static const double phoneShare = 0.58;

  /// A tablet: past this it stops being the small player.
  static const double phoneMaxSide = 320;

  /// Sideways speed, in points a second, that reads as throwing it away.
  static const double flickSpeed = 600;

  /// How much of the player may hang over a side before letting go closes it.
  static const double offShare = 0.4;

  /// What the player keeps clear of: the notch or Dynamic Island and the
  /// sides in [padding], and below whichever is tallest of the home
  /// indicator, the app's own tab bar and the keyboard.
  static EdgeInsets phoneInsets({
    required EdgeInsets padding,
    double bar = 0,
    double keyboard = 0,
  }) =>
      EdgeInsets.fromLTRB(
        padding.left,
        padding.top,
        padding.right,
        math.max(padding.bottom, math.max(bar, keyboard)),
      ) +
      const EdgeInsets.all(phoneMargin);

  /// The picture's shape inside a square of [phoneShare] of the short side:
  /// a vertical clip is as tall as a film is wide, not three times taller.
  static Size phoneSize(double aspect, Size area, EdgeInsets insets) {
    final a = clampAspect(aspect);
    final side = math.min(area.shortestSide * phoneShare, phoneMaxSide);
    final wide = a >= 1 ? Size(side, side / a) : Size(side * a, side);
    final room = insets.deflateSize(area);
    final fit = math.min(
      1.0,
      math.min(room.width / wide.width, room.height / wide.height),
    );
    final k = fit > 0 ? fit : 1.0;
    return Size(
      (wide.width * k).roundToDouble(),
      (wide.height * k).roundToDouble(),
    );
  }

  static Rect phoneRect(DockCorner c, Size size, Size area, EdgeInsets insets) {
    final left = c == DockCorner.topLeft || c == DockCorner.bottomLeft;
    final top = c == DockCorner.topLeft || c == DockCorner.topRight;
    return Rect.fromLTWH(
      left ? insets.left : area.width - insets.right - size.width,
      top ? insets.top : area.height - insets.bottom - size.height,
      size.width,
      size.height,
    );
  }

  /// As [dragged], but free to leave over either side: that is how it is
  /// thrown away.
  static Rect phoneDragged(Rect rect, Offset offset, Size area) {
    final r = rect.shift(offset);
    return Rect.fromLTWH(
      r.left.clamp(-r.width, math.max(-r.width, area.width)),
      r.top.clamp(0.0, math.max(0.0, area.height - r.height)),
      r.width,
      r.height,
    );
  }

  /// Which side a release throws the player off, or null when it stays.
  ///
  /// A flick counts only toward the side it was docked on: the same flick
  /// across the screen is a move to the other corner.
  static AxisDirection? thrownOff(
    Rect rect,
    Offset velocity,
    DockCorner from,
    Size area,
  ) {
    if (-rect.left > rect.width * offShare) return AxisDirection.left;
    if (rect.right - area.width > rect.width * offShare) {
      return AxisDirection.right;
    }
    if (velocity.dx.abs() < flickSpeed ||
        velocity.dx.abs() < velocity.dy.abs()) {
      return null;
    }
    final onLeft = from == DockCorner.topLeft || from == DockCorner.bottomLeft;
    if (onLeft && velocity.dx < 0) return AxisDirection.left;
    if (!onLeft && velocity.dx > 0) return AxisDirection.right;
    return null;
  }
}

enum _DockMode { none, docked, handingBack }

/// The corner player, Telegram-style: on the desktop, and on phones and
/// tablets ([onPhone]).
///
/// Owns no playback. It holds the [GlobalKey] of the PlayerPage that is in
/// the corner and where the corner window is. The page's State moves between
/// the /player route and PlayerDockHost under that key, so every timer,
/// subscription and the controller itself keep running across the move —
/// history ticks, auto-advance, subtitles, party sync and retries included.
///
/// Two channels, because they change at very different rates: this notifier
/// says *which* page is docked (rare, and it rebuilds the host), [geometry]
/// says where it is (every frame of a drag, and only relays the box out).
class PlayerDock extends ChangeNotifier {
  PlayerDock._();
  static final PlayerDock instance = PlayerDock._();

  /// Everywhere but a television, which has no pointer to drag one with.
  static bool get supported =>
      !isTvPlatform && (isDesktopPlatform || isMobilePlatform);

  /// The phone's corner player: one size, clear of the notch, the tab bar and
  /// the keyboard, and closed by throwing it off a side. The desktop's is
  /// resized by its edges and keeps to the window.
  static bool get onPhone => debugOnPhone ?? (supported && isMobilePlatform);

  @visibleForTesting
  static bool? debugOnPhone;

  /// Watches the app's Navigator for sheets, dialogs and menus.
  static final DockPopups popups = DockPopups._();

  static const _cornerKey = 'player_dock_corner';
  static const _widthKey = 'player_dock_width';

  _DockMode _mode = _DockMode.none;
  GlobalKey? _key;
  PlayerArgs? _args;
  bool _prefsRead = false;

  final _Pulse _geometry = _Pulse();

  /// Fires when the corner, size, aspect or drag offset changes.
  Listenable get geometry => _geometry;

  /// Opens /player. Set by the host, so this file does not import the router.
  void Function(PlayerArgs args)? openRoute;

  DockCorner corner = DockCorner.bottomRight;
  double width = DockGeometry.defaultWidth;
  double aspect = 16 / 9;
  Offset drag = Offset.zero;
  bool dragging = false;

  /// The host's last laid-out content area and player rect. Written during
  /// layout, without notifying: a drag ends in screen space and needs to know
  /// what it was dragged across.
  Size area = Size.zero;
  Rect? lastRect;

  /// What the phone's player keeps clear of besides the app's tab bar, set by
  /// the host from the screen it is on.
  EdgeInsets phonePadding = EdgeInsets.zero;
  double phoneKeyboard = 0;

  /// The height of the app's tab bar, up from the bottom of the screen. The
  /// last one measured: it stays the player's floor on the pages pushed over
  /// the bar, so opening one does not make it jump.
  double _bar = 0;

  /// The side it is leaving over, once thrown off the screen. The host closes
  /// it when it is out of sight.
  AxisDirection? get leaving => _leaving;
  AxisDirection? _leaving;

  bool get isDocked => _mode == _DockMode.docked;
  GlobalKey? get dockedKey => isDocked ? _key : null;
  PlayerArgs? get dockedArgs => isDocked ? _args : null;

  EdgeInsets get _phoneInsets => DockGeometry.phoneInsets(
    padding: phonePadding,
    bar: _bar,
    keyboard: phoneKeyboard,
  );

  /// The player's settled size in [area].
  Size sizeIn(Size area) => onPhone
      ? DockGeometry.phoneSize(aspect, area, _phoneInsets)
      : DockGeometry.sizeFor(width, aspect, area);

  /// Where the player belongs in [area] right now, drag included.
  Rect rectIn(Size area) {
    if (onPhone) return _phoneRectIn(area);
    final base = DockGeometry.rectFor(
      corner,
      DockGeometry.sizeFor(width, aspect, area),
      area,
    );
    return drag == Offset.zero ? base : DockGeometry.dragged(base, drag, area);
  }

  Rect _phoneRectIn(Size area) {
    final base = DockGeometry.phoneRect(
      corner,
      sizeIn(area),
      area,
      _phoneInsets,
    );
    final rect = drag == Offset.zero
        ? base
        : DockGeometry.phoneDragged(base, drag, area);
    const gap = DockGeometry.phoneMargin;
    return switch (_leaving) {
      null => rect,
      AxisDirection.left => rect.shift(Offset(-rect.right - gap, 0)),
      _ => rect.shift(Offset(area.width - rect.left + gap, 0)),
    };
  }

  /// The app's tab bar as laid out just now.
  void reportBar(double height) {
    if (height == _bar) return;
    _bar = height;
    if (onPhone && isDocked) _geometry.ping();
  }

  void dock({
    required GlobalKey key,
    required PlayerArgs args,
    required Size videoSize,
  }) {
    _readPrefs();
    _key = key;
    _args = args;
    _mode = _DockMode.docked;
    _setAspect(videoSize);
    drag = Offset.zero;
    dragging = false;
    _leaving = null;
    notifyListeners();
  }

  /// Back to the full player. Flip first, push second: the host stops
  /// building the page in the same frame the new route starts building it,
  /// which is what lets the GlobalKey carry the State across. A key that is
  /// built nowhere at the end of a frame is disposed.
  ///
  /// False, and nothing changes, when there is no host to hand back from.
  bool expand() {
    final args = _args;
    final open = openRoute;
    if (!isDocked || args == null || open == null) return false;
    _mode = _DockMode.handingBack;
    notifyListeners();
    open(args);
    return true;
  }

  /// Called by PlayerRoute.initState: the key of the page being handed back,
  /// or null for an ordinary open. No notify: the host already stopped
  /// showing it when [expand] flipped the mode.
  GlobalKey? takeHandBack() {
    if (_mode != _DockMode.handingBack) return null;
    final key = _key;
    _clear();
    return key;
  }

  /// Closes the corner player. Completes after the frame in which the page
  /// was disposed, so its history is saved and its stream stopped by then.
  Future<void> close() async {
    if (_mode == _DockMode.none) return;
    _clear();
    notifyListeners();
    await SchedulerBinding.instance.endOfFrame;
  }

  /// From PlayerPage.dispose. Silent: it runs while the tree is finalised.
  void forget(GlobalKey key) {
    if (_key == key) _clear();
  }

  /// A new episode or rendition can change the shape of the picture.
  void reportVideoSize(Size size) {
    if (!isDocked) return;
    final before = aspect;
    _setAspect(size);
    if ((aspect - before).abs() > 0.01) _geometry.ping();
  }

  void dragStart() {
    if (_leaving != null) return;
    dragging = true;
    drag = Offset.zero;
    // Caught on its way to a corner, it is dragged from where it was seen.
    final seen = lastRect;
    if (onPhone && seen != null && !area.isEmpty) {
      drag = seen.topLeft - rectIn(area).topLeft;
    }
    _geometry.ping();
  }

  void dragBy(Offset delta) {
    if (_leaving != null) return;
    drag += delta;
    _geometry.ping();
  }

  void dragEnd(Offset velocity) {
    if (_leaving != null) return;
    if (onPhone && !area.isEmpty) {
      _leaving = DockGeometry.thrownOff(rectIn(area), velocity, corner, area);
      if (_leaving != null) {
        dragging = false;
        _geometry.ping();
        return;
      }
    }
    if (!area.isEmpty) {
      corner = DockGeometry.nearest(rectIn(area), velocity, area);
    }
    drag = Offset.zero;
    dragging = false;
    _savePrefs();
    _geometry.ping();
  }

  void resizeBy(Offset delta) {
    if (area.isEmpty) return;
    width = DockGeometry.sizeFor(
      DockGeometry.resized(width, delta, corner, aspect),
      aspect,
      area,
    ).width;
    _geometry.ping();
  }

  void resizeEnd() => _savePrefs();

  void _clear() {
    _mode = _DockMode.none;
    _key = null;
    _args = null;
    drag = Offset.zero;
    dragging = false;
    _leaving = null;
  }

  void _setAspect(Size s) {
    if (s.width > 0 && s.height > 0) {
      aspect = DockGeometry.clampAspect(s.width / s.height);
    }
  }

  // The same box and the same direct access as DesktopWindow's geometry.
  void _readPrefs() {
    if (_prefsRead) return;
    _prefsRead = true;
    try {
      final box = Hive.box(AppConstants.settingsBox);
      final c = box.get(_cornerKey);
      if (c is int && c >= 0 && c < DockCorner.values.length) {
        corner = DockCorner.values[c];
      }
      final w = box.get(_widthKey);
      if (w is num && w > 0) width = w.toDouble();
    } catch (_) {}
  }

  void _savePrefs() {
    try {
      final box = Hive.box(AppConstants.settingsBox);
      box.put(_cornerKey, corner.index);
      box.put(_widthKey, width);
    } catch (_) {}
  }

  /// Back to a fresh, empty dock between widget tests.
  @visibleForTesting
  void debugReset() {
    _clear();
    openRoute = null;
    corner = DockCorner.bottomRight;
    width = DockGeometry.defaultWidth;
    aspect = 16 / 9;
    area = Size.zero;
    lastRect = null;
    phonePadding = EdgeInsets.zero;
    phoneKeyboard = 0;
    _bar = 0;
    debugOnPhone = null;
    popups.debugReset();
    _prefsRead = true;
  }
}

/// Whether a sheet, dialog or menu is up on the app's Navigator.
///
/// The corner player is drawn above that Navigator, so on a phone it would
/// sit on the buttons of a sheet that ought to cover it. The host hides it
/// for as long as one is open; it plays on, as it would under the sheet.
class DockPopups extends NavigatorObserver implements ValueListenable<bool> {
  DockPopups._();

  final Set<Route<dynamic>> _up = {};
  final ValueNotifier<bool> _any = ValueNotifier(false);

  @override
  bool get value => _any.value;

  @override
  void addListener(VoidCallback listener) => _any.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _any.removeListener(listener);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _opened(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _closed(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _closed(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) _closed(oldRoute);
    if (newRoute != null) _opened(newRoute);
  }

  void _opened(Route<dynamic> route) {
    if (route is PopupRoute && _up.add(route)) _sync();
  }

  void _closed(Route<dynamic> route) {
    if (_up.remove(route)) _sync();
  }

  /// After the frame when a page change took the popup with it: the listeners
  /// are above the Navigator that is being rebuilt.
  void _sync() {
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      scheduler.addPostFrameCallback((_) => _any.value = _up.isNotEmpty);
    } else {
      _any.value = _up.isNotEmpty;
    }
  }

  @visibleForTesting
  void debugReset() {
    _up.clear();
    _any.value = false;
  }
}

class _Pulse extends ChangeNotifier {
  void ping() => notifyListeners();
}
