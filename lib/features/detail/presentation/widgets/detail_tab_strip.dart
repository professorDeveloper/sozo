import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:soplay/core/glass/glass_surface.dart';
import 'package:soplay/core/widgets/app_tab_bar.dart';

/// The glass under the title page's top bar. While the tab strip is pinned
/// below, the strip's own pane carries on from this one.
///
/// Two panes and not one: the page's earlier sections are painted over its
/// later ones, so a pane of the strip's reaching up here would lie under
/// whatever has yet to leave the bar.
class DetailBarGlass extends StatelessWidget {
  const DetailBarGlass({
    super.key,
    required this.height,
    required this.visibility,
    required this.stripPinned,
    required this.backdrop,
  });

  final double height;
  final double visibility;
  final ValueListenable<bool> stripPinned;

  /// The strip's as well, while it is pinned.
  final BackdropKey backdrop;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: ValueListenableBuilder<bool>(
        valueListenable: stripPinned,
        builder: (_, pinned, _) => GlassEdge.frosted(
          visibility: pinned ? 1 : visibility,
          rim: !pinned,
          backdrop: pinned ? backdrop : null,
        ),
      ),
    ),
  );
}

/// Pins the tab strip under the collapsing header.
///
/// The height comes from [AppTabBar]'s own constants rather than being derived
/// here. Both detail skeletons stand in for this strip and have to match it to
/// the pixel; when each of the three carried its own arithmetic, one of them
/// used `kTextTabBarHeight` (48) against the real 46 + 2.5 + 0.5, and every
/// sliver below the pinned header sat 2pt out.
class DetailTabStrip extends SliverPersistentHeaderDelegate {
  const DetailTabStrip({
    required this.tabBar,
    required this.stripKey,
    required this.pinned,
    required this.backdrop,
  });
  final AppTabBar tabBar;
  final GlobalKey stripKey;
  final ValueNotifier<bool> pinned;

  /// See [DetailBarGlass.backdrop].
  final BackdropKey backdrop;

  /// The strip's full height, public because the page below it has to leave
  /// exactly this much room and used to guess with `kTextTabBarHeight` (48)
  /// against the real 46 + 2.5 + 0.5.
  static const double height = AppTabBar.stripHeight + AppTabBar.dividerHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    if (pinned.value != overlapsContent) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) pinned.value = overlapsContent;
      });
    }
    return Stack(
      key: stripKey,
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: _StripGlass(pinned: pinned, backdrop: backdrop),
          ),
        ),
        // Painted clear, but still there to a finger: a tap between two tabs
        // must not open the poster passing under them.
        Container(
          color: Colors.transparent,
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: AppTabBar.stripHeight,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: RepaintBoundary(child: tabBar),
            ),
          ),
        ),
      ],
    );
  }

  @override
  double get maxExtent => height;

  @override
  double get minExtent => height;

  /// Compared on what actually changes.
  ///
  /// The old version compared the TabBar instances, which are freshly
  /// allocated on every build and have no `==` — so this always returned true
  /// and only looked like an optimisation.
  @override
  bool shouldRebuild(DetailTabStrip old) =>
      !identical(tabBar.controller, old.tabBar.controller) ||
      backdrop != old.backdrop ||
      tabBar.labels.length != old.tabBar.labels.length;
}

/// The strip's glass. It grows down out of the bar as the strip docks, and
/// stays with the strip, thinning, when the strip lets go.
class _StripGlass extends StatefulWidget {
  const _StripGlass({required this.pinned, required this.backdrop});

  final ValueListenable<bool> pinned;
  final BackdropKey backdrop;

  @override
  State<_StripGlass> createState() => _StripGlassState();
}

class _StripGlassState extends State<_StripGlass>
    with SingleTickerProviderStateMixin {
  late final AnimationController _dock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    value: widget.pinned.value ? 1 : 0,
  );

  @override
  void initState() {
    super.initState();
    widget.pinned.addListener(_onPinned);
  }

  @override
  void didUpdateWidget(_StripGlass old) {
    super.didUpdateWidget(old);
    if (identical(old.pinned, widget.pinned)) return;
    old.pinned.removeListener(_onPinned);
    widget.pinned.addListener(_onPinned);
    _onPinned();
  }

  void _onPinned() {
    final on = widget.pinned.value;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _dock.value = on ? 1 : 0;
    } else if (on) {
      _dock.forward();
    } else {
      _dock.reverse();
    }
  }

  @override
  void dispose() {
    widget.pinned.removeListener(_onPinned);
    _dock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => ListenableBuilder(
      listenable: Listenable.merge([_dock, widget.pinned]),
      builder: (_, _) {
        final on = widget.pinned.value;
        final t = Curves.easeOutCubic.transform(_dock.value);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              bottom: on ? box.maxHeight * (1 - t) : 0,
              child: GlassEdge.frosted(
                visibility: on ? 1 : t,
                backdrop: on ? widget.backdrop : null,
              ),
            ),
          ],
        );
      },
    ),
  );
}
