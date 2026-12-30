import 'package:flutter/material.dart';
import 'package:soplay/core/widgets/shimmer_wrapper.dart';

import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/core/widgets/poster_hero.dart';
import 'detail_header_skeleton.dart';
import 'detail_hero.dart';
import 'package:soplay/core/widgets/app_tab_bar.dart';

/// The detail page while it loads, for a title somebody tapped: its poster and
/// its name exactly where the loaded page draws them, over placeholders for
/// what is not known yet.
///
/// The strip copies `DetailTabStrip`, and the grid under it copies
/// DetailRelatedSection in `detail_related.dart`: its delegate, padding and
/// cell shape. Change that grid and this follows it, as does `_PosterGridSk`
/// in `detail_skeleton.dart`.
class DetailPreviewSkeleton extends StatelessWidget {
  const DetailPreviewSkeleton({
    super.key,
    required this.preview,
    this.heroTag,
    this.waiting,
  });

  final MovieEntity preview;
  final String? heroTag;

  /// Stands in the meta line's place once the source is taking long.
  final Widget? waiting;

  @override
  Widget build(BuildContext context) {
    // Exactly the loaded page's header height, from the same function. Half a
    // point of disagreement here is a visible jolt, because the poster has
    // just been animated into this precise rectangle.
    final height = detailHeroHeight(
      context,
      poster: preview.thumbnail?.isNotEmpty ?? false,
    );

    return CustomScrollView(
      // The list underneath is placeholder content; letting somebody fling it
      // and then swapping in the real page mid-scroll is disorienting.
      physics: const NeverScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: height,
            child: DetailHeroBackground(
              thumbnail: preview.thumbnail,
              banner: preview.banner,
              title: preview.title,
              heroTag: heroTag,
            ),
          ),
        ),
        SliverToBoxAdapter(
          // The placeholders arrive after the poster, not with it. Painted
          // from the first frame they are grey bars sitting under an image
          // that is still crossing the screen.
          child: _LateFade(
            hasFlight: heroTag != null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                waiting ?? const SizedBox.shrink(),
                // One sweep for all of them, and nothing real inside it: it
                // paints over whatever it wraps.
                ShimmerWrapper(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DetailHeaderSkeleton(meta: waiting == null),
                      const _TabStripSk(),
                      const SizedBox(height: 4),
                      const _RelatedGridSk(),
                      const SizedBox(height: 32),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The pinned tab strip.
///
/// Nothing stood here at all, so the grid below started 49pt too high and the
/// whole page slid up the moment the strip appeared.
class _TabStripSk extends StatelessWidget {
  const _TabStripSk();

  /// From [AppTabBar], not a fourth copy of the arithmetic.
  ///
  /// Three places used to compute this strip's height independently — the
  /// pinned delegate, this skeleton and the no-preview one — and one of them
  /// was wrong, which put every sliver below the header 2pt out. The label
  /// box and the indicator stay separate here because the bars are drawn
  /// inside the first and the underline sits below it.
  static const double _labelHeight =
      AppTabBar.stripHeight - AppTabBar.indicatorWeight;
  static const double _indicatorWeight = AppTabBar.indicatorWeight;
  static const double _dividerHeight = AppTabBar.dividerHeight;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(
          height: _labelHeight,
          child: Padding(
            // Matches DetailTabStrip's leading inset and the TabBar's own
            // 14pt label padding, so the bars land where the labels will.
            padding: EdgeInsetsDirectional.only(start: 8),
            child: Row(
              children: [
                _TabLabelSk(width: 48),
                _TabLabelSk(width: 58),
                _TabLabelSk(width: 62),
              ],
            ),
          ),
        ),
        const SizedBox(height: _indicatorWeight),
        const SizedBox(height: _dividerHeight),
      ],
    );
  }
}

class _TabLabelSk extends StatelessWidget {
  const _TabLabelSk({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: _Block(width: width, height: 11),
    );
  }
}

/// The 'Similar' grid most pages open on — same delegate, padding and cell
/// shape as DetailRelatedSection in `detail_related.dart`.
class _RelatedGridSk extends StatelessWidget {
  const _RelatedGridSk();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        gridDelegate: responsiveGridDelegate(
          context: context,
          mobileCrossAxisCount: 3,
          crossAxisSpacing: 8,
          mainAxisSpacing: 14,
          childAspectRatio: 0.66,
        ),
        // Two rows on a phone: enough to read as a grid, and the real one
        // paints over them before anybody scrolls past.
        itemCount: 6,
        itemBuilder: (_, _) => const _RelatedCardSk(),
      ),
    );
  }
}

/// One cell: poster, title line, year line.
///
/// The year line is laid out even though it holds nothing, exactly as
/// _RelatedCard does — it is what leaves the poster its height, so dropping it
/// would make these posters taller than the ones that replace them.
class _RelatedCardSk extends StatelessWidget {
  const _RelatedCardSk();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _Block(height: double.infinity, radius: 8)),
        SizedBox(height: 6),
        // The two boxes are the real card's line heights — 12pt at 1.25 and
        // 11pt at 1.3 — with a shorter bar inked inside each.
        SizedBox(
          height: 15,
          child: Row(
            children: [
              Expanded(flex: 5, child: _Block(height: 9)),
              Spacer(),
            ],
          ),
        ),
        SizedBox(
          height: 14,
          child: Row(
            children: [
              Expanded(flex: 2, child: _Block(height: 8)),
              Spacer(flex: 3),
            ],
          ),
        ),
      ],
    );
  }
}

/// One shimmering placeholder.
///
/// The shimmer stays for the parts that really are unknown — it is the
/// standard signal that something is on its way, and removing it everywhere
/// would leave the lower half of the page looking simply empty.
class _Block extends StatelessWidget {
  const _Block({this.width, required this.height, this.radius = 6});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    // A plain box. The sweep comes from the one ShimmerWrapper around them all.
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// Fades in on the second half of the route transition.
///
/// Same window as the header's own overlays, so the whole page assembles in
/// one movement: the poster crosses, then everything else settles around it.
/// Fully visible when there is no route animation to read.
///
/// Stateful only so the [CurvedAnimation] can be disposed. Built inside
/// `build` it looked harmless, but its constructor attaches a status listener
/// to the parent unconditionally and only `dispose()` detaches it — so every
/// rebuild left another listener on the route's animation, for the life of
/// the route, three at a time in this widget.
class _LateFade extends StatefulWidget {
  const _LateFade({required this.hasFlight, required this.child});

  /// Only delay when a poster is actually crossing — see the same field on
  /// `_HeroOverlayFade` in detail_hero.dart.
  final bool hasFlight;

  final Widget child;

  @override
  State<_LateFade> createState() => _LateFadeState();
}

class _LateFadeState extends State<_LateFade> {
  CurvedAnimation? _curve;
  Animation<double>? _parent;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animation = widget.hasFlight
        ? ModalRoute.of(context)?.animation
        : null;
    if (identical(animation, _parent)) return;
    _curve?.dispose();
    _parent = animation;
    _curve = animation == null
        ? null
        : CurvedAnimation(
            parent: animation,
            curve: const Interval(0.45, 1.0, curve: Curves.easeOut),
            reverseCurve: Curves.easeIn,
          );
  }

  @override
  void dispose() {
    _curve?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = _curve;
    if (curve == null) return widget.child;
    return FadeTransition(opacity: curve, child: widget.child);
  }
}
