import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:soplay/core/glass/glass_surface.dart';
import 'package:soplay/core/widgets/app_tab_bar.dart';

/// The glass under the title page's top bar, until the tab strip pins below
/// it and draws one pane for both ([DetailTabStrip]).
class DetailBarGlass extends StatelessWidget {
  const DetailBarGlass({
    super.key,
    required this.height,
    required this.visibility,
    required this.stripPinned,
  });

  final double height;
  final double visibility;
  final ValueListenable<bool> stripPinned;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: ValueListenableBuilder<bool>(
        valueListenable: stripPinned,
        builder: (_, pinned, _) =>
            GlassEdge(visibility: pinned ? 0 : visibility),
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
    required this.above,
  });
  final AppTabBar tabBar;
  final GlobalKey stripKey;
  final ValueNotifier<bool> pinned;

  /// Height of the bar over the strip, which its glass covers as well.
  final double above;

  /// How far past the screen's top the glass runs, so the frame in which the
  /// strip lets go shows no gap there.
  static const double _bleed = 80;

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
        Positioned(
          top: -(above + _bleed),
          left: 0,
          right: 0,
          bottom: 0,
          child: IgnorePointer(
            child: ValueListenableBuilder<bool>(
              valueListenable: pinned,
              builder: (_, on, _) => GlassEdge(visibility: on ? 1 : 0),
            ),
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
              child: tabBar,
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
      above != old.above ||
      tabBar.labels.length != old.tabBar.labels.length;
}
