import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The controller of a list that sits inside a scrolling page and is nearly as
/// tall as the window.
///
/// Such a list takes every drag that starts on it. This one passes the page
/// what is the page's: going down, the page scrolls to its end before the list
/// moves; going back up, the page follows once the list is at its top.
class PageLinkedScrollController extends ScrollController {
  PageLinkedScrollController(this.page);

  /// The page's position, or null where the list stands on its own.
  final ScrollPosition? Function() page;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _PageLinkedPosition(
    page: page,
    physics: physics,
    context: context,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
    oldPosition: oldPosition,
    debugLabel: debugLabel,
  );
}

class _PageLinkedPosition extends ScrollPositionWithSingleContext {
  _PageLinkedPosition({
    required this.page,
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  });

  final ScrollPosition? Function() page;

  ScrollPosition? get _page {
    final p = page();
    return p != null && p.hasPixels && p.hasContentDimensions ? p : null;
  }

  /// Moves the page by its share of [by] and returns what is left for the
  /// list. Positive is further down the page.
  double _movePage(double by) {
    final p = _page;
    if (p == null) return by;
    final double share;
    if (by > 0) {
      final overscrolled = math.max(0.0, minScrollExtent - pixels);
      final room = math.max(0.0, p.maxScrollExtent - p.pixels);
      share = math.min(math.max(0.0, by - overscrolled), room);
    } else {
      final own = math.max(0.0, pixels - minScrollExtent);
      final room = math.max(0.0, p.pixels - p.minScrollExtent);
      share = -math.min(math.max(0.0, -by - own), room);
    }
    if (share != 0) p.jumpTo(p.pixels + share);
    return by - share;
  }

  @override
  void applyUserOffset(double delta) {
    final rest = -_movePage(-delta);
    if (rest != 0) super.applyUserOffset(rest);
  }

  @override
  void pointerScroll(double delta) {
    final rest = delta == 0 ? delta : _movePage(delta);
    if (rest != 0 || delta == 0) super.pointerScroll(rest);
  }

  @override
  void goBallistic(double velocity) {
    final p = _page;
    if (p is ScrollPositionWithSingleContext && _isPages(p, velocity)) {
      super.goBallistic(0);
      p.goBallistic(velocity);
      return;
    }
    super.goBallistic(velocity);
  }

  /// Whether a fling is the page's: the same split as [_movePage].
  bool _isPages(ScrollPosition p, double velocity) {
    if (velocity > 0) return p.pixels < p.maxScrollExtent - 0.5;
    if (velocity == 0) return false;
    return pixels <= minScrollExtent && p.pixels > p.minScrollExtent + 0.5;
  }
}
