import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/core/widgets/side_scroll.dart';
import 'package:soplay/features/home/presentation/section_label_text.dart';
import 'package:soplay/features/home/presentation/widgets/home_section_header.dart';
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

/// The two lines under every card on Home.
const double homeCaptionSize = 12.5;
const double homeSubcaptionSize = 11;

/// The caption strip under a Home rail card: the 6dp gap, one title line at
/// 1.25, and, on the cards that have one, a second line at 1.3 — the caption
/// exactly as the cards build it.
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
      scaler.scale(homeCaptionSize) * 1.25 +
      (subtitle ? scaler.scale(homeSubcaptionSize) * 1.3 : 0);
}

/// How tall a Home rail has to be for a [posterHeight] cover to be shown whole
/// with its caption underneath.
///
/// The caption is the same strip under every rail, so only the cover is passed
/// in.
double homeRailHeight(
  BuildContext context, {
  required double posterHeight,
  bool subtitle = true,
}) => posterHeight + homeRailCaptionHeight(context, subtitle: subtitle);

/// A computer's card in a row of posters: a whole 2:3 poster, two lines for
/// the title and one for the year.
const double _deskCardWidth = 152;
const double _deskCardInset = 6;
const double _deskPosterHeight = (_deskCardWidth - _deskCardInset * 2) * 1.5;

/// The poster card every rail on Home draws, so a cover is whole in all of them.
double get homePosterCardWidth => isDesktopPlatform ? _deskCardWidth : 118;
double get homePosterHeight =>
    isDesktopPlatform ? _deskPosterHeight : homeRailPosterHeight;

/// What the hover lift needs above and below the card.
const double _deskRowInset = 4;

double _deskCaptionHeight(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  return 16 + scaler.scale(15) * 1.3 * 2 + scaler.scale(12.5) * 1.3;
}

/// The height of a row of posters on Home, its skeleton's included.
double homeRowHeight(BuildContext context) => isDesktopPlatform
    ? _deskPosterHeight + _deskCaptionHeight(context) + _deskRowInset * 2
    : homeRailHeight(context, posterHeight: homeRailPosterHeight);

class MovieSection extends StatelessWidget {
  const MovieSection({
    super.key,
    required this.title,
    required this.movies,
    required this.type,
    required this.slug,
    this.onSeeAll,
  });

  final String title;
  final String type;
  final String slug;
  final List<MovieEntity> movies;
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HomeSectionHeader(
            title: sectionLabelText(title),
            onTap: !_hasMore
                ? null
                : onSeeAll ??
                      () => context.push(
                        '/view-all',
                        extra: ViewAllEntity(
                          type: type,
                          slug: slug,
                          name: sectionLabelText(title),
                        ),
                      ),
          ),
          SizedBox(
            height: homeRowHeight(context),
            child: SideScroll(
              captionHeight: _deskCaptionHeight(context),
              builder: (scroll) => ListView.builder(
                controller: scroll,
                scrollDirection: Axis.horizontal,
                // Don't clip the hover scale/ring on desktop.
                clipBehavior: isDesktopPlatform ? Clip.none : Clip.hardEdge,
                padding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: isDesktopPlatform ? _deskRowInset : 0,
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

  static const Duration _lift = Duration(milliseconds: 120);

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
  Widget build(BuildContext context) => isDesktopPlatform
      ? KeyboardFocusable(
          onPressed: _openDetail,
          onMenu: _showActions,
          builder: (context, ring) => _card(context, ringed: ring),
        )
      : _card(context, ringed: false);

  Widget _card(BuildContext context, {required bool ringed}) {
    final movie = widget.movie;
    final quality = primaryQuality(movie);
    final desktop = isDesktopPlatform;

    // Sozo-Desktop item sizing/styling on desktop; untouched on mobile.
    final width = homePosterCardWidth;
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
        duration: _lift,
        curve: Curves.easeOut,
        // foregroundDecoration paints the keyboard's ring OVER the poster, so
        // the image stays full-bleed (no permanent inset gap) without it.
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: ringed ? AppColors.textPrimary : Colors.transparent,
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

    final title = Text(
      movieTitle(movie),
      maxLines: desktop ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: AppColors.textPrimary,
        fontSize: desktop ? 15 : homeCaptionSize,
        fontWeight: desktop ? FontWeight.w800 : FontWeight.w600,
        height: desktop ? 1.3 : 1.25,
      ),
    );
    final year = movie.year == null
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
                  color: desktop ? AppColors.textHint : AppColors.textSecondary,
                  fontSize: desktop ? 12.5 : homeSubcaptionSize,
                  fontWeight: desktop ? FontWeight.w600 : FontWeight.w400,
                  height: 1.3,
                ),
              ),
            ],
          );

    final content = SizedBox(
      width: width,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: desktop ? _deskCardInset : 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            cover,
            SizedBox(height: desktop ? 10 : 6),
            if (desktop)
              SizedBox(
                height: _deskCaptionHeight(context) - 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [title, const SizedBox(height: 5), ?year],
                ),
              )
            else ...[
              FixedTextLines(
                fontSize: homeCaptionSize,
                lineHeight: 1.25,
                child: title,
              ),
              FixedTextLines(
                fontSize: homeSubcaptionSize,
                lineHeight: 1.3,
                child: year,
              ),
            ],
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
          scale: _hover || ringed ? 1.05 : 1.0,
          duration: _lift,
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
    return ShimmerWrapper(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            HomeSectionHeader.skeleton(context, width: 148),
            const HomeSkeletonRow(),
          ],
        ),
      ),
    );
  }
}

/// The row of cards under a heading while its titles are on their way.
class HomeSkeletonRow extends StatelessWidget {
  const HomeSkeletonRow({super.key});

  @override
  Widget build(BuildContext context) {
    final desktop = isDesktopPlatform;
    return SizedBox(
      height: homeRowHeight(context),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: desktop ? 10 : 12,
          vertical: desktop ? _deskRowInset : 0,
        ),
        itemCount: desktop ? 16 : 6,
        itemBuilder: (_, _) => Padding(
          padding: EdgeInsets.symmetric(horizontal: desktop ? 0 : 4),
          child: const HomeRailSkeletonCard(),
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
    if (isDesktopPlatform) {
      return const SizedBox(
        width: _deskCardWidth,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: _deskCardInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: HomeSkeletonBox(
                  width: double.infinity,
                  height: double.infinity,
                  radius: 12,
                ),
              ),
              SizedBox(height: 10),
              FixedTextLines(
                fontSize: 15,
                lineHeight: 1.3,
                lines: 2,
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: HomeSkeletonBox(width: 112, height: 13, radius: 4),
                ),
              ),
              SizedBox(height: 6),
              FixedTextLines(fontSize: 12.5, lineHeight: 1.3),
            ],
          ),
        ),
      );
    }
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
              fontSize: homeCaptionSize,
              lineHeight: 1.25,
              child: HomeSkeletonBox(width: 90, height: 11, radius: 3),
            ),
            FixedTextLines(
              fontSize: homeSubcaptionSize,
              lineHeight: 1.3,
              child: HomeSkeletonBox(width: 40, height: 10, radius: 3),
            ),
          ],
        ),
      ),
    );
  }
}
