import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/localization/line_height.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/ui/decode_width.dart';
import 'package:soplay/core/widgets/item_appear.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/poster_hero.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/domain/entities/view_all.dart';
import 'package:soplay/features/home/presentation/widgets/home_shared_widgets.dart';
import 'package:soplay/features/home/presentation/widgets/home_ui_helpers.dart';
import 'package:soplay/features/home/presentation/widgets/title_actions.dart';

/// The cover inside a Home rail card: 110dp wide — the 118dp card less the 4dp
/// padding down each side — at the height the rail has always left it once the
/// caption underneath is taken out.
///
/// Declared rather than re-derived from the poster's 2:3, because the rails
/// were drawn around this height and deriving it would shift every cover on
/// Home by three points to fix a problem nobody has.
const double homeRailPosterHeight = 161.625;

/// The caption strip under a Home rail card: the 6dp gap, one 11.5pt title line
/// at 1.25, and, on the cards that have one, a 10pt second line at 1.3 — the
/// caption exactly as the cards build it.
///
/// Measured against the reader's text size rather than declared flat, because
/// every rail on Home used to pin its height at a constant (195 here, 170 for
/// the thumbnail rails) while the caption inside it grew with the system text
/// slider. The cover above the caption is the Column's [Expanded] child, so
/// every point the caption gained came out of the POSTER instead of the rail:
/// at 2x the 110x162 cover was squeezed to 110x134 and the artwork cropped, at
/// 3x it was close to square. Search answers the same question the same way, in
/// searchGridDelegate.
double homeRailCaptionHeight(BuildContext context, {bool subtitle = true}) {
  final scaler = MediaQuery.textScalerOf(context);
  return 6 +
      scaler.scale(11.5) * 1.25 +
      (subtitle ? scaler.scale(10) * 1.3 : 0);
}

/// How tall a Home rail has to be for a [posterHeight] cover to be shown whole
/// with its caption underneath.
///
/// The rails differ in their cover — a 2:3 poster here, a wide thumbnail in
/// Continue Watching and in the downloads — but the caption is the same strip
/// under all of them, so only the cover is passed in.
double homeRailHeight(
  BuildContext context, {
  required double posterHeight,
  bool subtitle = true,
}) => posterHeight + homeRailCaptionHeight(context, subtitle: subtitle);

class MovieSection extends StatelessWidget {
  const MovieSection({
    super.key,
    required this.title,
    required this.movies,
    this.isHighlighted = false,
    required this.type,
    required this.slug,
    this.onSeeAll,
  });

  final String title;
  final String type;
  final String slug;
  final List<MovieEntity> movies;
  final bool isHighlighted;
  final VoidCallback? onSeeAll;

  /// Whether this rail has anywhere to page into.
  ///
  /// A catalogue's rails do not: AniList's "Releasing now" is the whole of
  /// what AniList was asked for, and the backend says so by sending a null
  /// `viewAll`. That arrived here as an empty type and slug, the header stayed
  /// a button anyway, and tapping it pushed `/view-all` with nothing in it —
  /// which the API answered with a 404 and the user read as the app being
  /// broken. A row that leads nowhere should not look like a row that does.
  bool get _hasMore => onSeeAll != null || type.isNotEmpty || slug.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final header = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(17, 18, 20, 14),
      child: Row(
        children: [
          // The accent tick is on EVERY row now, not only the highlighted
          // one — it is the mark that carries the chosen colour down the
          // whole of Home. Highlighted rows keep their distinction by being
          // taller and gradient-filled.
          Container(
            width: 3,
            height: isHighlighted ? 19 : 15,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: isHighlighted
                    ? [AppColors.primaryLight, AppColors.primary]
                    : [
                        AppColors.primary,
                        AppColors.primary.withValues(alpha: 0.55),
                      ],
              ),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
                height: lineHeightFor(context, 1.1),
              ),
            ),
          ),
          if (_hasMore)
            Icon(
              Icons.chevron_right_rounded,
              color: isHighlighted ? AppColors.primary : AppColors.textHint,
              size: 22,
            ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!_hasMore)
            header
          else
            // The padding is INSIDE the InkWell: outside it, the tappable strip
            // was only as tall as the title text (~19dp).
            HomeSectionTapTarget(
              onTap: () {
                // The strip is a button that leaves the screen, and until now the
                // only thing that said so was the dip. On a phone a tap that
                // navigates is expected to be felt.
                HapticFeedback.selectionClick();
                if (onSeeAll != null) {
                  onSeeAll!();
                  return;
                }
                context.push(
                  '/view-all',
                  extra: ViewAllEntity(type: type, slug: slug, name: title),
                );
              },
              child: header,
            ),
          SizedBox(
            height: isDesktopPlatform
                ? 300
                : homeRailHeight(context, posterHeight: homeRailPosterHeight),
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              // Don't clip the hover scale/ring on desktop.
              clipBehavior: isDesktopPlatform ? Clip.none : Clip.hardEdge,
              padding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: isDesktopPlatform ? 4 : 0,
              ),
              itemCount: movies.length > 16 ? 16 : movies.length,
              itemBuilder: (_, index) => ItemAppear(
                index: index,
                // A rail scrolls sideways, so its cards come in from the edge
                // they are travelling from, one after the other.
                axis: Axis.horizontal,
                child: _MovieCard(
                  movie: movies[index],
                  // Section slug + position: unique on screen even when two
                  // rows carry the same title, and stable across a rebuild.
                  heroTag: 'poster:$slug:$index',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MovieCard extends StatefulWidget {
  const _MovieCard({required this.movie, this.heroTag});

  final MovieEntity movie;

  /// Threaded, but currently inert: `PosterHero.flightEnabled` is false, so
  /// nothing flies. Kept so the flight is one word away from coming back.
  final String? heroTag;

  @override
  State<_MovieCard> createState() => _MovieCardState();
}

class _MovieCardState extends State<_MovieCard> {
  bool _hover = false;

  void _openDetail() {
    final movie = widget.movie;
    if (movie.url.isNotEmpty) {
      // Only on a card that actually opens something. Firing before the empty
      // -url check would make a dead card feel exactly like a live one.
      HapticFeedback.selectionClick();
      context.push(
        '/detail',
        extra: DetailArgs(
          contentUrl: movie.url,
          preview: movie,
          // The card's own source. Without it the detail page falls back to
          // whatever Hive calls current, which is a different source the moment
          // the two have drifted — and then it looks this title up in a
          // catalogue that has never heard of it.
          provider: movie.provider.isNotEmpty ? movie.provider : null,
        ),
      );
    }
  }

  void _showActions() =>
      showTitleActions(context, movie: widget.movie, onDetails: _openDetail);

  @override
  Widget build(BuildContext context) {
    final movie = widget.movie;
    final quality = primaryQuality(movie);
    final desktop = isDesktopPlatform;

    // Sozo-Desktop item sizing/styling on desktop; untouched on mobile.
    final width = desktop ? 152.0 : 118.0;
    final radius = desktop ? 12.0 : 10.0;

    // Computed once here rather than inside the image, so the tile and the
    // hero shuttle resolve byte-identical cache keys.
    //
    // Desktop used to pass null here and take the poster at its published
    // size into a 152-point tile. The tile is the same 152 points whatever the
    // platform, so there was never a reason for the two to differ, and the one
    // that skipped the resize was the one whose window holds the most tiles.
    final decodeWidth = decodeWidthFor(
      width,
      MediaQuery.devicePixelRatioOf(context),
    );

    final cover = Expanded(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        // foregroundDecoration paints the hover ring OVER the poster, so the
        // image stays full-bleed (no permanent inset gap) when not hovered.
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: desktop && _hover
                ? AppColors.textPrimary
                : Colors.transparent,
            width: 2.5,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Only the IMAGE flies, not the card. Carrying the badges and
              // the gradient along would mean interpolating a 9pt quality
              // chip up to header size, which reads as a glitch rather than
              // a transition.
              PosterHero(
                tag: widget.heroTag,
                url: movie.thumbnail,
                fromRadius: radius,
                // The SAME number goes to both, and that is the whole point:
                // memCacheWidth becomes part of the image-cache key, so a
                // shuttle that measured its own width would miss the cache
                // this tile just filled and fly a blank frame.
                memCacheWidth: decodeWidth,
                child: HomeNetworkImage(
                  url: movie.thumbnail,
                  borderRadius: BorderRadius.zero,
                  placeholderIcon: Icons.movie_outlined,
                  memCacheWidth: decodeWidth,
                ),
              ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SizedBox(
                  height: 40,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [Color(0x99000000), Color(0x00000000)],
                      ),
                    ),
                  ),
                ),
              ),
              if (quality != null)
                // Directional, not physical: in Arabic — the largest
                // translation the app ships — the poster's reading order
                // flips and a badge pinned to `right` lands over the start of
                // the artwork instead of the far corner.
                PositionedDirectional(
                  top: 6,
                  end: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      quality,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        height: 1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    final content = SizedBox(
      width: width,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: desktop ? 6 : 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            cover,
            SizedBox(height: desktop ? 10 : 6),
            FixedTextLines(
              fontSize: desktop ? 15 : 11.5,
              lineHeight: desktop ? 1.3 : 1.25,
              lines: desktop ? 2 : 1,
              child: Text(
                movieTitle(movie),
                maxLines: desktop ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: desktop ? 15 : 11.5,
                  fontWeight: desktop ? FontWeight.w800 : FontWeight.w600,
                  height: desktop ? 1.3 : 1.25,
                ),
              ),
            ),
            SizedBox(height: desktop ? 6 : 0),
            FixedTextLines(
              fontSize: desktop ? 12.5 : 10,
              lineHeight: 1.3,
              child: movie.year == null
                  ? null
                  : Row(
                      children: [
                        if (desktop) ...[
                          const Icon(
                            Icons.calendar_today_rounded,
                            size: 12,
                            color: AppColors.textHint,
                          ),
                          const SizedBox(width: 5),
                        ],
                        Text(
                          movie.year.toString(),
                          style: TextStyle(
                            color: desktop
                                ? AppColors.textHint
                                : AppColors.textSecondary,
                            fontSize: desktop ? 12.5 : 10,
                            fontWeight: desktop
                                ? FontWeight.w600
                                : FontWeight.w400,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );

    if (!desktop) {
      return HoverTap(
        onTap: _openDetail,
        onLongPress: _showActions,
        child: content,
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: _openDetail,
        onLongPress: _showActions,
        onSecondaryTap: _showActions,
        child: AnimatedScale(
          scale: _hover ? 1.06 : 1.0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          child: content,
        ),
      ),
    );
  }
}

/// What stands in for a [MovieSection] while its titles are being fetched.
///
/// On a phone this is laid out as the section itself is — a header strip and a
/// 195dp rail of cards — because it is replaced in place by one. It used to be
/// a bare 160dp strip of posters with no header, about 62dp short of the
/// section that landed on top of it, so "Picked for you" arriving shoved
/// everything below it down the page while the reader was looking at it.
///
/// The card is [HomeRailSkeletonCard], the same one HomeSkeleton puts in its
/// rails: the two stand in for the same [_MovieCard], and while each kept its
/// own copy of the geometry the copies could drift apart one edit at a time.
class CollectionLoadingRow extends StatelessWidget {
  const CollectionLoadingRow({super.key});

  @override
  Widget build(BuildContext context) {
    final desktop = isDesktopPlatform;
    if (!desktop) {
      return ShimmerWrapper(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The header's own padding and the exact box the title text
              // reserves, so the rail below starts at the same y as the real
              // one's.
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(17, 18, 20, 14),
                child: FixedTextLines(
                  fontSize: 17,
                  lineHeight: lineHeightFor(context, 1.1),
                  child: const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: HomeSkeletonBox(width: 132, height: 13, radius: 4),
                  ),
                ),
              ),
              SizedBox(
                height: homeRailHeight(
                  context,
                  posterHeight: homeRailPosterHeight,
                ),
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: 6,
                  itemBuilder: (_, _) => const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: HomeRailSkeletonCard(),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    const cardW = 152.0;
    const posterH = 225.0;
    return ShimmerWrapper(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
        child: SizedBox(
          height: posterH + 40,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.zero,
            itemCount: 6,
            itemBuilder: (_, i) => const Padding(
              padding: EdgeInsetsDirectional.only(end: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HomeSkeletonBox(width: cardW, height: posterH, radius: 12),
                  SizedBox(height: 10),
                  HomeSkeletonBox(width: cardW * 0.8, height: 13, radius: 4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What one card of a Home poster rail looks like while it is still loading.
///
/// The single definition for both rails that wait on the same [_MovieCard] —
/// [CollectionLoadingRow] and HomeSkeleton's. The caption is built out of the
/// same [FixedTextLines] boxes and the same numbers as the real card's, so it
/// reserves what the card reserves at any text size and the poster is the same
/// shape before and after the data lands.
class HomeRailSkeletonCard extends StatelessWidget {
  const HomeRailSkeletonCard({super.key});

  @override
  Widget build(BuildContext context) {
    // Two caption lines, matching _MovieCard — a third line here would make the
    // skeleton poster shorter than the real one.
    return const SizedBox(
      width: 118,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: HomeSkeletonBox(
                width: double.infinity,
                height: double.infinity,
                radius: 10,
              ),
            ),
            SizedBox(height: 6),
            FixedTextLines(
              fontSize: 11.5,
              lineHeight: 1.25,
              child: HomeSkeletonBox(width: 90, height: 11, radius: 3),
            ),
            FixedTextLines(
              fontSize: 10,
              lineHeight: 1.3,
              child: HomeSkeletonBox(width: 40, height: 10, radius: 3),
            ),
          ],
        ),
      ),
    );
  }
}
