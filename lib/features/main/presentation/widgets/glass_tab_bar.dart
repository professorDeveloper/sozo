import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, VelocityTracker, kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SemanticsRole;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:soplay/core/glass/app_glass.dart';
import 'package:soplay/core/glass/glass_surface.dart';
import 'package:soplay/core/theme/app_colors.dart';

import 'glass_tab_motion.dart';
import 'tab_label_fit.dart';

/// One place in the bar: its name, already in the reader's language, and its
/// glyph.
@immutable
class GlassTabItem {
  const GlassTabItem({required this.label, required this.icon});

  final String label;

  /// Drawn in both states — iOS fills a tab's symbol whether it is chosen or
  /// not, and lets the tint say which is.
  final IconData icon;
}

/// The phone's floating tab bar: iOS 26's capsule of Liquid Glass, with the
/// chosen tab under a separate lens.
///
/// The bar is a full capsule, [unit] tall at rest (Sozo's 62, the system's
/// own), as wide as the box it is given less [sideRoom] a side. The tabs
/// share it, [pad] of glass in from either end; the glyphs, labels and pill
/// grow and shrink with the bar's [height] ([_Geometry.scale]) — the shell
/// shrinks the bar while a list is read downward, and everything on it
/// shrinks with it rather than a smaller box round the same glyphs. Each tab
/// is a filled glyph over a semibold label, the chosen one in Sozo's brand
/// colour and the rest in the text colour.
///
/// **The lens.** At rest the chosen tab sits on a pill of fill laid in the
/// bar ([lensInset] in from its top and foot, a little wider than its tab:
/// [pillWidthFor]). A finger on the bar turns it into glass: the bar grows
/// a little about its centre, and the pill becomes a clear lens standing out
/// of the bar, bending what is under it at its rim — the glyphs near it
/// magnified. Dragged, the lens follows the finger and is drawn out along
/// its way by its speed; let go, it lands on the nearest tab — or one
/// further, flicked — on a spring, squashing once as it stops. Each tab the
/// finger crosses is a selection tick, and the tab under the finger lights
/// as it passes.
///
/// **Without glass** ([glass] false: a weak phone, or the reader turned the
/// glass off in Profile → Appearance) the capsule is a solid fill with no
/// shader and no blur, and the pill itself follows the finger in place of
/// the lens: the same bar, at the cost of a few transforms.
///
/// **Right to left.** In Arabic the first tab is the rightmost. The tabs'
/// order is kept in [GlassTabMotion]; only where a tab stands on the screen
/// is mirrored ([_Geometry]), so a finger, the lens, the glyphs and a screen
/// reader's row all agree on which tab is where.
///
/// **The phone's own settings.** Reduce Motion: nothing springs or
/// stretches — the lens cuts straight to where it goes. Reduce Transparency:
/// the glass is an opaque fill ([GlassGroup]). Increase Contrast: a crisp
/// edge on the glass. A screen reader finds a tab bar of tabs, each with its
/// name, its selected state and a tap. The labels do not grow with the
/// phone's text size — a tab's label is set at one size, the bar being a
/// fixed thing — and a long label is fitted to its tab ([tabLabelFit]); the
/// shell swaps in a plain bar for readers who need larger text.
///
/// It draws the whole width it is given and [boxHeightFor] its height; only
/// the bar itself takes a touch.
class GlassTabBar extends StatefulWidget {
  const GlassTabBar({
    super.key,
    required this.tabs,
    required this.index,
    required this.onTap,
    this.glass = true,
    this.height = unit,
    this.wrapTab,
  });

  /// The bar's height at rest: every size below is given at it, and drawn
  /// [height] / [unit] as large.
  static const double unit = 62;

  /// The room round the bar inside its box, for what grows out of it under
  /// a finger — the bar by [pressedGrowth], the lens past its top and foot —
  /// so the glass is never drawn outside the box that reads the screen for
  /// it.
  static const double sideRoom = 16;
  static const double headRoom = 8;

  /// How tall the box of a bar [height] tall is.
  static double boxHeightFor(double height) => height + 2 * headRoom;

  /// The glass either side of the tabs, inside the bar.
  static const double pad = 8;

  /// The resting pill: how far in from the bar's top and foot it stays.
  static const double lensInset = 4;

  /// The resting pill's width on tabs [pitch] wide, on a bar [barHeight]
  /// tall. Measured on the system's four-tab bar, 62 tall: 97 on 86-point
  /// tabs, 104.4 on 95.5 — the pill grows with its tab, but by less than the
  /// tab does; between and beyond, the line through those two. On a taller
  /// bar the pill is as much wider as it is taller, so it keeps the long
  /// capsule rather than going round.
  ///
  /// Five tabs on a phone are narrower than any the line was measured on,
  /// and there it would have the pill reach into the next tab's label. So
  /// under [roomyPitch] the overhang shrinks with the tab, to none at
  /// [snugPitch]: the resting pill is then exactly as wide as its tab.
  static double pillWidthFor(double pitch, {double barHeight = unit}) {
    final measured =
        97 + (pitch - 86) * (104.4 - 97) / (95.5 - 86) + (barHeight - unit);
    final room = ((pitch - snugPitch) / (roomyPitch - snugPitch)).clamp(
      0.0,
      1.0,
    );
    return pitch + (measured - pitch) * room;
  }

  static const double snugPitch = 68;
  static const double roomyPitch = 80;

  /// Under a finger: the bar's growth (287 over 274, measured on the
  /// system's), its height, and the lens's — its growth over the resting
  /// pill, and its height. Heights at [unit].
  static const double pressedGrowth = 287 / 274;
  static const double pressedHeight = 66;
  static const double pressedLensWidth = 115 / 92.7;
  static const double pressedLensHeight = 75;

  /// The glyph, its centre under the bar's top, and the label's box top, at
  /// [unit]: set by the ink against the system's own bar.
  static const double glyphSize = 27;
  static const double glyphCentre = 24;
  static const double labelTop = 37;

  /// The label's semibold size at [unit].
  static const double labelSize = 10;

  /// What the bar and the lens are keyed by, for a test to find them.
  static const Key barKey = Key('glass-tab-bar');
  static const Key lensKey = Key('glass-tab-lens');

  final List<GlassTabItem> tabs;
  final int index;

  /// A tab chosen — the one already showing included, so the shell can
  /// treat a second tap as "refresh".
  final ValueChanged<int> onTap;

  /// Liquid glass, or the solid capsule.
  final bool glass;

  /// The bar's height at rest.
  final double height;

  /// Wraps tab [index]'s touch slot — an empty box over the tab, carrying
  /// its semantics — in something of the shell's own: a coach mark's anchor.
  final Widget Function(int index, Widget slot)? wrapTab;

  @override
  State<GlassTabBar> createState() => _GlassTabBarState();
}

class _GlassTabBarState extends State<GlassTabBar>
    with SingleTickerProviderStateMixin {
  late GlassTabMotion _motion = GlassTabMotion(
    index: widget.index,
    count: widget.tabs.length,
  );
  late final Ticker _ticker;
  Duration? _lastFrame;

  /// Told on every frame something moves; what is drawn from [_motion]
  /// listens to it and is laid out or painted again, never built.
  final _Clock _clock = _Clock();

  /// The tab lit: the one under the finger while it is held, otherwise the
  /// one chosen.
  late int _lit = widget.index;

  /// Whether the lens is up — glass stands over the bar: it changes what is
  /// built, so it is followed only as it crosses.
  bool _lensUp = false;

  /// The finger on the bar.
  int? _pointer;
  double _downX = 0;
  bool _dragged = false;
  VelocityTracker _velocity = VelocityTracker.withKind(PointerDeviceKind.touch);

  /// The tab the finger last lit, for the tick as it crosses into another.
  int? _under;

  /// Whether the tabs run right to left here.
  bool _rtl = false;

  /// Read here, where the phone's settings are depended on, and not from a
  /// pointer's callback: a finger lifted as the bar is taken down would look
  /// them up from a deactivated element.
  bool get _still => _motion.still;

  _Spec get _spec => _Spec(
    count: widget.tabs.length,
    height: widget.height,
    rtl: _rtl,
    lifts: widget.glass,
  );

  _Geometry get _geometry => _Geometry(
    size: (context.findRenderObject() as RenderBox?)?.size ?? Size.zero,
    spec: _spec,
  );

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onFrame);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion.still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _rtl = Directionality.of(context) == TextDirection.rtl;
  }

  @override
  void didUpdateWidget(GlassTabBar old) {
    super.didUpdateWidget(old);
    if (old.tabs.length != widget.tabs.length) {
      // The reader changed which tabs the bar holds: a lens counted in the
      // old tabs would stand between two of the new ones.
      _motion = GlassTabMotion(index: widget.index, count: widget.tabs.length)
        ..still = _still;
      _pointer = null;
      _under = null;
      _lit = widget.index;
      _lensUp = false;
      _ticker.stop();
      return;
    }
    if (old.index != widget.index) {
      _motion.select(widget.index);
      if (_pointer == null) _lit = widget.index;
      _run();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  // ── The clock ──────────────────────────────────────────────────────────

  void _onFrame(Duration elapsed) {
    final last = _lastFrame;
    _lastFrame = elapsed;
    _motion.advance(
      last == null ? 1 / 60 : (elapsed - last).inMicroseconds / 1e6,
    );
    if (_motion.atRest) {
      _motion.settle();
      _ticker.stop();
    }
    _tick();
  }

  void _run() {
    if (_still) {
      _motion.settle();
      _tick();
      return;
    }
    if (!_ticker.isActive) {
      _lastFrame = null;
      _ticker.start();
    }
  }

  /// One frame's news: what is laid out and painted from the springs is
  /// told, and the one thing that changes the tree is checked.
  void _tick() {
    _clock.tell();
    final lensUp = widget.glass && (_motion.held || _motion.press > 0.01);
    if (lensUp != _lensUp && mounted) setState(() => _lensUp = lensUp);
  }

  // ── The finger ─────────────────────────────────────────────────────────

  double _at(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return _motion.lens;
    return _geometry.tabAt(box.globalToLocal(global).dx);
  }

  void _down(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _downX = event.position.dx;
    _dragged = false;
    _velocity = VelocityTracker.withKind(event.kind);
    _velocity.addPosition(event.timeStamp, event.position);
    final at = _at(event.position);
    _motion.touch(at);
    _light(_motion.under(at));
    _run();
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    _velocity.addPosition(event.timeStamp, event.position);
    if (!_dragged && (event.position.dx - _downX).abs() > kTouchSlop) {
      _dragged = true;
    }
    final at = _at(event.position);
    _motion.drag(at);
    _light(_motion.under(at));
    _run();
  }

  void _up(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    _velocity.addPosition(event.timeStamp, event.position);
    // Along the tabs, not across the screen: in Arabic a flick to the left
    // runs toward the later tabs.
    final across = _velocity.getVelocity().pixelsPerSecond.dx;
    final chosen = _motion.release(
      _at(event.position),
      speed: _rtl ? -across : across,
      dragged: _dragged,
    );
    _pointer = null;
    _under = null;
    setState(() => _lit = chosen);
    _run();
    widget.onTap(chosen);
  }

  void _cancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _under = null;
    _motion.cancel();
    setState(() => _lit = widget.index);
    _run();
  }

  /// The tab under the finger lights, with a tick as the finger crosses into
  /// it — the first touch included, when it lands on a tab that is not the
  /// one showing: that is a tab being changed, and the phone says so.
  void _light(int tab) {
    if (tab == _under) return;
    final first = _under == null;
    _under = tab;
    if (!first || tab != widget.index) HapticFeedback.selectionClick();
    if (tab != _lit) setState(() => _lit = tab);
  }

  /// A screen reader's tap on a tab: what a finger's tap does, without the
  /// lens rising for a finger that is not there.
  void _tapTab(int index) {
    _motion.select(index);
    _run();
    setState(() => _lit = index);
    widget.onTap(index);
  }

  // ── Drawing ────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    _motion.still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final tabs = widget.tabs;
    final spec = _spec;
    final android = defaultTargetPlatform == TargetPlatform.android;
    return SizedBox(
      width: double.infinity,
      height: GlassTabBar.boxHeightFor(widget.height),
      child: LayoutBuilder(
        builder: (context, box) {
          final geometry = _Geometry(size: box.biggest, spec: spec);
          _motion.pitch = geometry.pitch;
          final scale = geometry.scale;
          // One size for every name: shrunk, when one does not fit its tab,
          // by the one factor the widest needs.
          final fit = tabLabelFit(
            labels: [for (final tab in tabs) tab.label],
            style: _Label.styleOf(context, scale),
            room: math.max(0.0, geometry.pitch - 4),
            direction: Directionality.of(context),
          );
          // Its own ground for words: the bar must not lean on a scaffold's
          // Material above it for its labels' style.
          return Material(
            type: MaterialType.transparency,
            child: Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                // The bar.
                IgnorePointer(
                  child: widget.glass
                      ? GlassGroup(
                          blend: 18,
                          // An Android phone has no system glass to match:
                          // its bar is drawn nearer UIKit's own.
                          recipe: android ? GlassRecipe.androidBar : null,
                          child: CustomSingleChildLayout(
                            delegate: _BarLayout(_motion, _clock, spec),
                            // No shadow: under see-through glass it would
                            // show through as a stain. The rim and the bend
                            // lift it off the page.
                            child: const GlassShape(key: GlassTabBar.barKey),
                          ),
                        )
                      : CustomSingleChildLayout(
                          delegate: _BarLayout(_motion, _clock, spec),
                          child: const _SolidCapsule(key: GlassTabBar.barKey),
                        ),
                ),
                // The pill the chosen tab rests on, in the bar; on glass it
                // gives way to the lens under a finger.
                IgnorePointer(
                  child: CustomPaint(
                    painter: _PillPainter(
                      _motion,
                      _clock,
                      spec,
                      _pillColor(android: android),
                    ),
                  ),
                ),
                // The lens, glass held over the bar by a finger: a group of
                // its own beside the bar's, never inside it. Under the
                // glyphs: it bends the bar and the page, and the glyphs
                // stand over it whole — magnified near it by the flow, crisp
                // and at their full tint while a finger drags it; seen
                // through the lens they went soft and pale, and their thin
                // strokes broke up at its rim.
                if (_lensUp && widget.glass)
                  IgnorePointer(
                    child: ListenableBuilder(
                      listenable: _clock,
                      builder: (context, _) => GlassGroup(
                        kind: GlassKind.lens,
                        recipe: android ? GlassRecipe.androidLens : null,
                        visibility: _motion.press,
                        child: CustomSingleChildLayout(
                          delegate: _LensLayout(_motion, _clock, spec),
                          child: const GlassShape(key: GlassTabBar.lensKey),
                        ),
                      ),
                    ),
                  ),
                // What stands on the glass.
                IgnorePointer(
                  child: ExcludeSemantics(
                    child: Flow(
                      delegate: _ContentFlow(_motion, _clock, spec),
                      clipBehavior: Clip.none,
                      children: [
                        for (var i = 0; i < tabs.length; i++) ...[
                          _Glyph(tab: tabs[i], active: i == _lit, scale: scale),
                          _Label(
                            tab: tabs[i],
                            active: i == _lit,
                            scale: scale,
                            fit: fit,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                // What takes a touch, and what a screen reader finds.
                CustomSingleChildLayout(
                  delegate: _BarLayout(_motion, _clock, spec),
                  child: _barTouch(),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// The resting pill: on glass a shade of it, darker on the system's glass
  /// and lighter on an Android phone's; on the solid capsule the lighter
  /// one. With Appearance → "Colour the tab bar" on, the brand's colour.
  Color _pillColor({required bool android}) {
    if (AppColors.isNavTinted) {
      return AppColors.primary.withValues(alpha: widget.glass ? 0.26 : 0.20);
    }
    if (!widget.glass || android) return GlassRecipe.androidBarPill;
    return GlassRecipe.restLens;
  }

  /// The bar's touch: a finger anywhere on it, and a tab bar of tabs to a
  /// screen reader. The row follows the reading direction, as the drawn tabs
  /// do.
  Widget _barTouch() {
    final tabs = widget.tabs;
    final wrap = widget.wrapTab;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _cancel,
      child: Semantics(
        role: SemanticsRole.tabBar,
        container: true,
        explicitChildNodes: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: GlassTabBar.pad),
          child: Row(
            children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final slot = Semantics(
                        role: SemanticsRole.tab,
                        container: true,
                        selected: i == widget.index,
                        button: true,
                        label: tabs[i].label,
                        onTap: () => _tapTab(i),
                        child: const SizedBox.expand(),
                      );
                      return wrap == null ? slot : wrap(i, slot);
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the layouts and painters need to know besides the springs.
@immutable
class _Spec {
  const _Spec({
    required this.count,
    required this.height,
    required this.rtl,
    required this.lifts,
  });

  final int count;

  /// The bar's height at rest.
  final double height;

  /// The tabs run right to left.
  final bool rtl;

  /// A finger raises a lens of glass; false, the pill itself follows it
  /// and stays inside the bar.
  final bool lifts;

  @override
  bool operator ==(Object other) =>
      other is _Spec &&
      other.count == count &&
      other.height == height &&
      other.rtl == rtl &&
      other.lifts == lifts;

  @override
  int get hashCode => Object.hash(count, height, rtl, lifts);
}

/// Where everything is, for a box of [size].
class _Geometry {
  _Geometry({required this.size, required this.spec})
    : scale = spec.height / GlassTabBar.unit,
      pitch =
          math.max(
            0.0,
            size.width - 2 * GlassTabBar.sideRoom - 2 * GlassTabBar.pad,
          ) /
          math.max(spec.count, 1);

  final Size size;
  final _Spec spec;
  final double pitch;

  /// How much larger than at [GlassTabBar.unit] the bar is drawn.
  final double scale;

  int get count => spec.count;

  /// The bar at rest: its height, width and left edge.
  double get height => spec.height;
  double get width => count * pitch + 2 * GlassTabBar.pad;
  double get left => (size.width - width) / 2;

  /// The bar's centre line and top, from the box's top.
  double get centreY => size.height / 2;
  double get top => centreY - height / 2;

  /// Where tab [at] (a tab's index, or between two) stands along the bar,
  /// counted from its left end in tab widths: mirrored right to left.
  double _slot(double at) => spec.rtl ? count - 1 - at : at;

  /// The centre of tab [at], across.
  double tabX(double at) => left + GlassTabBar.pad + (_slot(at) + 0.5) * pitch;

  /// The tab under [x], as a tab's index or between two.
  double tabAt(double x) {
    if (pitch <= 0) return 0;
    return _slot((x - left - GlassTabBar.pad) / pitch - 0.5);
  }

  /// The bar as it stands: grown about its centre under a finger.
  Rect bar(GlassTabMotion motion) {
    final p = motion.press.clamp(0.0, 1.0);
    final w = width * (1 + (GlassTabBar.pressedGrowth - 1) * p);
    final h =
        height + (GlassTabBar.pressedHeight - GlassTabBar.unit) * scale * p;
    return Rect.fromCenter(
      center: Offset(size.width / 2, centreY),
      width: w,
      height: h,
    );
  }

  /// The lens's centre across, as it stands.
  double lensX(GlassTabMotion motion) => tabX(motion.lens);

  /// The lens — the resting pill, or the clear glass under a finger — as it
  /// stands: grown by the press, drawn out by the jelly. Where the bar
  /// raises no lens, the pill keeps its resting size and stays in the bar.
  Rect lens(GlassTabMotion motion) {
    final p = spec.lifts ? motion.press.clamp(0.0, 1.0) : 0.0;
    final j = motion.jelly;
    final rest = GlassTabBar.pillWidthFor(pitch, barHeight: height);
    var w = _lerp(rest, rest * GlassTabBar.pressedLensWidth, p) * (1 + j);
    var h =
        _lerp(
          height - 2 * GlassTabBar.lensInset,
          GlassTabBar.pressedLensHeight * scale,
          p,
        ) *
        (1 - 0.42 * j);
    var cx = lensX(motion);
    if (p < 1) {
      // At rest it stays inside the bar, its ends just clear of the bar's
      // curve; under a finger it may stand out of it.
      final inner = bar(motion).deflate(GlassTabBar.lensInset);
      final room = 1 - p;
      w = math.min(w, _lerp(w, inner.width, room));
      h = math.min(h, _lerp(h, inner.height, room));
      final half = w / 2;
      final lo = inner.left + half;
      final hi = inner.right - half;
      if (lo <= hi) cx = _lerp(cx, cx.clamp(lo, hi), room);
    }
    return Rect.fromCenter(center: Offset(cx, centreY), width: w, height: h);
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;
}

/// What a layout or a painter is told when the springs move.
class _Clock extends ChangeNotifier {
  void tell() => notifyListeners();
}

/// Lays out the bar — and, over it, what takes its touches — where the
/// springs have it, without building anything again.
class _BarLayout extends SingleChildLayoutDelegate {
  _BarLayout(this.motion, Listenable clock, this.spec) : super(relayout: clock);

  final GlassTabMotion motion;
  final _Spec spec;

  Rect _bar(Size size) => _Geometry(size: size, spec: spec).bar(motion);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(_bar(constraints.biggest).size);

  @override
  Offset getPositionForChild(Size size, Size childSize) => _bar(size).topLeft;

  @override
  bool shouldRelayout(_BarLayout old) =>
      old.motion != motion || old.spec != spec;
}

/// Lays out the lens where the springs have it.
class _LensLayout extends SingleChildLayoutDelegate {
  _LensLayout(this.motion, Listenable clock, this.spec)
    : super(relayout: clock);

  final GlassTabMotion motion;
  final _Spec spec;

  Rect _lens(Size size) => _Geometry(size: size, spec: spec).lens(motion);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(_lens(constraints.biggest).size);

  @override
  Offset getPositionForChild(Size size, Size childSize) => _lens(size).topLeft;

  @override
  bool shouldRelayout(_LensLayout old) =>
      old.motion != motion || old.spec != spec;
}

/// The resting pill: a fill in the bar under the chosen tab, thinning away
/// as the lens rises under a finger — or, where no lens rises, following
/// the finger itself.
class _PillPainter extends CustomPainter {
  _PillPainter(this.motion, Listenable clock, this.spec, this.color)
    : super(repaint: clock);

  final GlassTabMotion motion;
  final _Spec spec;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final shown = spec.lifts ? 1 - motion.press.clamp(0.0, 1.0) : 1.0;
    if (shown <= 0.001) return;
    final lens = _Geometry(size: size, spec: spec).lens(motion);
    final border = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(lens.height / 2),
    );
    canvas.drawPath(
      border.getOuterPath(lens),
      Paint()..color = color.withValues(alpha: color.a * shown),
    );
  }

  @override
  bool shouldRepaint(_PillPainter old) =>
      old.motion != motion || old.spec != spec || old.color != color;
}

/// Places what stands on the glass: each tab's glyph and label over its
/// slot, magnified near the lens under a finger. Children come in pairs,
/// glyph then label, one pair a tab.
class _ContentFlow extends FlowDelegate {
  _ContentFlow(this.motion, Listenable clock, this.spec)
    : super(repaint: clock);

  final GlassTabMotion motion;
  final _Spec spec;

  /// How near the lens a glyph is magnified, and by how much at most.
  static const double _reach = 70;
  static const double _magnify = 0.14;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) {
    final geometry = _Geometry(size: constraints.biggest, spec: spec);
    return i.isEven
        ? BoxConstraints.tight(Size.square(geometry.height))
        : BoxConstraints.tightFor(
            width: math.max(0, geometry.pitch - 4),
            height: 16 * geometry.scale,
          );
  }

  @override
  void paintChildren(FlowPaintingContext context) {
    final geometry = _Geometry(size: context.size, spec: spec);
    final p = motion.press.clamp(0.0, 1.0);
    final lensX = geometry.lensX(motion);
    final top = geometry.top;
    final k = geometry.scale;
    final glyphY = top + GlassTabBar.glyphCentre * k;
    for (var i = 0; i < spec.count; i++) {
      final x = geometry.tabX(i.toDouble());
      final near = (1 - (x - lensX).abs() / _reach).clamp(0.0, 1.0);
      final scale = 1 + _magnify * p * near;
      final glyph = context.getChildSize(i * 2)!;
      context.paintChild(i * 2, transform: _place(x, glyphY, glyph, scale));
      final label = context.getChildSize(i * 2 + 1)!;
      final labelY = top + GlassTabBar.labelTop * k + label.height / 2;
      context.paintChild(
        i * 2 + 1,
        // Magnified about the glyph, so the word moves down with it.
        transform: _place(x, labelY, label, scale, pivotY: glyphY),
      );
    }
  }

  /// A child of [size] centred on ([x], [y]), scaled by [scale] about its
  /// centre — or about [pivotY], across its centre.
  Matrix4 _place(
    double x,
    double y,
    Size size,
    double scale, {
    double? pivotY,
  }) {
    final py = pivotY ?? y;
    return Matrix4.identity()
      ..translateByDouble(x, py, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-size.width / 2, y - py - size.height / 2, 0, 1);
  }

  @override
  bool shouldRepaint(_ContentFlow old) =>
      old.motion != motion || old.spec != spec;

  @override
  bool shouldRelayout(_ContentFlow old) => old.spec != spec;
}

/// The capsule without glass: a near-opaque fill of the page's own colour,
/// no shader and no blur — the cheap, always-smooth bar.
class _SolidCapsule extends StatelessWidget {
  const _SolidCapsule({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => DecoratedBox(
        decoration: ShapeDecoration(
          // On AMOLED the page is #000000, and a black pad on it has no edge
          // at all: lifted off pure black, the capsule keeps its shape.
          color: AppColors.isBlack
              ? const Color(0xF00E0E0E)
              : AppColors.background.withValues(alpha: 0.941),
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(box.biggest.shortestSide / 2),
          ),
          // A black shadow only separates the bar from a page lighter than
          // black; on AMOLED it is a faint light halo instead.
          shadows: [
            AppColors.isBlack
                ? BoxShadow(
                    color: Colors.white.withValues(alpha: 0.10),
                    blurRadius: 18,
                    spreadRadius: -6,
                  )
                : const BoxShadow(
                    color: Color(0x66000000),
                    blurRadius: 24,
                    spreadRadius: -4,
                    offset: Offset(0, 10),
                  ),
          ],
        ),
      ),
    );
  }
}

/// A tab's glyph, filled in both states; the tint says which is chosen.
class _Glyph extends StatelessWidget {
  const _Glyph({required this.tab, required this.active, required this.scale});

  final GlassTabItem tab;
  final bool active;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Icon(
        tab.icon,
        size: GlassTabBar.glyphSize * scale,
        color: active ? AppColors.primary : AppColors.textPrimary,
      ),
    );
  }
}

/// A tab's label: semibold, [GlassTabBar.labelSize] at the bar's unit and
/// grown or shrunk with it, one line, fitted to its tab, never grown by the
/// phone's text size.
class _Label extends StatelessWidget {
  const _Label({
    required this.tab,
    required this.active,
    required this.scale,
    required this.fit,
  });

  final GlassTabItem tab;
  final bool active;
  final double scale;

  /// The bar's one factor for every name ([tabLabelFit]).
  final double fit;

  /// The name's style at the bar's [scale].
  static TextStyle styleOf(
    BuildContext context,
    double scale, {
    Color? color,
  }) => (Theme.of(context).textTheme.labelSmall ?? const TextStyle()).copyWith(
    fontSize: GlassTabBar.labelSize * scale,
    fontWeight: FontWeight.w600,
    height: 1,
    letterSpacing: 0,
    color: color,
  );

  @override
  Widget build(BuildContext context) {
    final style = styleOf(
      context,
      scale,
      color: active ? AppColors.primary : AppColors.textPrimary,
    );
    // The bar's one fit, the same for every name: the `FittedBox` is a floor
    // that never acts.
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          tab.label,
          maxLines: 1,
          textScaler: fittedScaler(TextScaler.noScaling, style.fontSize!, fit),
          style: style,
        ),
      ),
    );
  }
}
