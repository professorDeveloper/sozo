import 'dart:async';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/features/home/presentation/widgets/title_actions.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/extensions/provider_media_kind.dart';
import 'package:soplay/core/localization/line_height.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/tv/tv.dart';
import 'package:soplay/features/banners/domain/entities/banner_item.dart';
import 'package:soplay/features/banners/presentation/bloc/banners_bloc.dart';
import 'package:soplay/features/banners/presentation/open_banner.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/home/domain/entities/hero_slide.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/presentation/widgets/desktop_hero.dart';
import 'package:soplay/features/home/presentation/widgets/home_shared_widgets.dart';
import 'package:soplay/features/home/presentation/widgets/home_ui_helpers.dart';

class HomeBanner extends StatefulWidget {
  const HomeBanner({
    super.key,
    required this.slides,
    required this.topPadding,
    this.showSkeleton = true,
    this.topmost = true,
  });

  /// Whether the hero is the first thing on Home, where the page's own scroll
  /// moves its artwork.
  final bool topmost;

  final List<HeroSlide> slides;
  final double topPadding;
  final bool showSkeleton;

  @override
  State<HomeBanner> createState() => _HomeBannerState();
}

class _HomeBannerState extends State<HomeBanner> {
  late final PageController _ctrl;
  Timer? _timer;

  /// The slide shown. The dots alone listen: rebuilding the pager as it
  /// crosses to the next slide costs a frame in the middle of the swipe.
  final _page = ValueNotifier<int>(0);
  final Set<String> _trackedBanners = {};

  @override
  void initState() {
    super.initState();
    _ctrl = PageController();
    // The computer's hero counts for itself.
    if (!isDesktopPlatform) _startTimer();
    _trackBannerView(0);
  }

  @override
  void didUpdateWidget(HomeBanner old) {
    super.didUpdateWidget(old);
    // Another source: the pager goes with its slides and comes back at the
    // first one.
    _page.value = math.min(_page.value, math.max(0, widget.slides.length - 1));
  }

  /// Counted afresh from every slide and every touch, so a slide never leaves
  /// as its button is being reached for.
  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 7), (_) {
      if (!mounted || widget.slides.length < 2 || _scrolledPast) return;
      if (MediaQuery.disableAnimationsOf(context) ||
          !TickerMode.valuesOf(context).enabled) {
        return;
      }
      if (!_ctrl.hasClients) return;
      // Auto-advancing on top of a drag or a fling yanked the slide out from
      // under the finger; skip this tick and take the next one instead.
      if (_ctrl.position.isScrollingNotifier.value) return;
      final next = (_page.value + 1) % widget.slides.length;
      _ctrl.animateToPage(
        next,
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  /// Nothing moves behind the bar while the reader is down the page.
  bool get _scrolledPast {
    if (!widget.topmost) return false;
    final page = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    return page != null &&
        page.hasPixels &&
        page.pixels > mobileHeroHeight(context) / 2;
  }

  void _trackBannerView(int index) {
    if (index >= widget.slides.length) return;
    final slide = widget.slides[index];
    if (slide is BannerHeroSlide && _trackedBanners.add(slide.banner.id)) {
      if (mounted) {
        context.read<BannersBloc>().add(BannersView(slide.banner.id));
      }
    }
  }

  Future<void> _onBannerTap(BannerItem item) => openBanner(context, item);

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl.dispose();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.slides.isEmpty) {
      return widget.showSkeleton
          ? ShimmerWrapper(
              child: HomeBannerSkeleton(topPadding: widget.topPadding),
            )
          : const SizedBox.shrink();
    }

    if (isDesktopPlatform) {
      return DesktopHero(
        slides: widget.slides,
        topPadding: widget.topPadding,
        onBannerTap: _onBannerTap,
        onPageShown: _trackBannerView,
      );
    }

    return SizedBox(
      height: mobileHeroHeight(context),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Listener(
            onPointerDown: (_) => _timer?.cancel(),
            onPointerUp: (_) => _startTimer(),
            onPointerCancel: (_) => _startTimer(),
            child: PageView.builder(
              controller: _ctrl,
              // Open at the top, where the artwork grows with a pull.
              clipBehavior: Clip.none,
              allowImplicitScrolling: true,
              physics: const BouncingScrollPhysics(parent: PageScrollPhysics()),
              itemCount: widget.slides.length,
              onPageChanged: (i) {
                _page.value = i;
                _trackBannerView(i);
              },
              itemBuilder: (_, index) => _HeroMotion(
                pages: _ctrl,
                index: index,
                topmost: widget.topmost,
                child: _SlideContent(
                  slide: widget.slides[index],
                  onBannerTap: _onBannerTap,
                ),
              ),
            ),
          ),
          if (widget.slides.length > 1)
            Positioned(
              left: 16,
              right: 16,
              bottom: 12,
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: ValueListenableBuilder<int>(
                    valueListenable: _page,
                    builder: (context, page, _) =>
                        _HeroDots(count: widget.slides.length, index: page),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Where the hero's words and buttons stand: clear of the dots under them,
/// which stay put while the slides pass.
const double _heroFoot = 34;
const double _heroButton = 48;

/// Everything on the hero stands on one line down its middle, over its dots.
/// On a TV it starts where the rails under it do.
CrossAxisAlignment get _heroAlign =>
    isTvPlatform ? CrossAxisAlignment.start : CrossAxisAlignment.center;
TextAlign get _heroTextAlign =>
    isTvPlatform ? TextAlign.start : TextAlign.center;

/// Where a slide is in its pager and in the page, for the artwork under it to
/// move by ([_HeroArt]).
class _HeroMotion extends InheritedWidget {
  const _HeroMotion({
    required this.pages,
    required this.index,
    required this.topmost,
    required super.child,
  });

  final PageController pages;
  final int index;
  final bool topmost;

  @override
  bool updateShouldNotify(_HeroMotion old) =>
      old.pages != pages || old.index != index || old.topmost != topmost;
}

/// The hero's artwork, slower than what stands on it: sideways as the slides
/// pass, down as the page scrolls, and growing into a pull.
///
/// Only painted elsewhere, by a [Flow]: nothing is built or laid out as it
/// moves, and no layer is made for it to be faded in.
class _HeroArt extends StatelessWidget {
  const _HeroArt({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = context.dependOnInheritedWidgetOfExactType<_HeroMotion>();
    if (motion == null || MediaQuery.disableAnimationsOf(context)) {
      return Stack(fit: StackFit.expand, children: [child, const _TopShade()]);
    }
    return ClipRect(
      clipper: const _OpenTop(),
      child: Flow(
        clipBehavior: Clip.none,
        delegate: _HeroArtFlow(
          pages: motion.pages,
          index: motion.index,
          scroll: motion.topmost
              ? Scrollable.maybeOf(context, axis: Axis.vertical)?.position
              : null,
        ),
        children: [child, const _TopShade()],
      ),
    );
  }
}

/// Keeps the clock and the bar's icons readable over the artwork. Grows with
/// it on a pull, or its own top edge would show.
class _TopShade extends StatelessWidget {
  const _TopShade();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.center,
        // Even down to the bar under the clock: a poster's own title may run
        // behind the logo.
        colors: [Color(0xCC000000), Color(0xB3000000), Color(0x00000000)],
        stops: [0, 0.4, 1],
      ),
    ),
  );
}

class _OpenTop extends CustomClipper<Rect> {
  const _OpenTop();

  @override
  Rect getClip(Size size) =>
      // A pixel short of the shade over it, or it shows as a bright line there
      // whenever the page stops between two pixels.
      Rect.fromLTRB(0, -size.height, size.width, size.height - 1);

  @override
  bool shouldReclip(_OpenTop old) => false;
}

class _HeroArtFlow extends FlowDelegate {
  _HeroArtFlow({required this.pages, required this.index, this.scroll})
    : super(repaint: Listenable.merge([pages, scroll]));

  final PageController pages;
  final int index;
  final ScrollPosition? scroll;

  @override
  void paintChildren(FlowPaintingContext context) {
    final size = context.size;
    var dx = 0.0;
    if (pages.hasClients && pages.position.haveDimensions) {
      dx = ((pages.page ?? index) - index).clamp(-1.0, 1.0) * size.width * 0.3;
    }
    final scroll = this.scroll;
    final y = scroll != null && scroll.hasPixels ? scroll.pixels : 0.0;
    final transform = Matrix4.identity();
    var shade = Matrix4.identity();
    if (y < 0) {
      final grown = (size.height - y) / size.height;
      transform
        ..translateByDouble(size.width / 2, size.height, 0, 1)
        ..scaleByDouble(grown, grown, 1, 1)
        ..translateByDouble(-size.width / 2, -size.height, 0, 1);
      shade = transform;
    } else {
      transform.translateByDouble(dx, y * 0.4, 0, 1);
    }
    context.paintChild(0, transform: transform);
    context.paintChild(1, transform: shade);
  }

  @override
  bool shouldRepaint(_HeroArtFlow old) =>
      old.pages != pages || old.index != index || old.scroll != scroll;
}

/// Which slide this is. The current one is drawn long.
class _HeroDots extends StatelessWidget {
  const _HeroDots({required this.count, required this.index});

  static const double size = 6;

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: isTvPlatform
        ? MainAxisAlignment.start
        : MainAxisAlignment.center,
    children: [
      for (var i = 0; i < count; i++)
        AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          width: i == index ? 18 : size,
          height: size,
          margin: EdgeInsetsDirectional.only(start: i == 0 ? 0 : 5),
          decoration: ShapeDecoration(
            color: Colors.white.withValues(alpha: i == index ? 0.95 : 0.35),
            shape: const StadiumBorder(),
          ),
        ),
    ],
  );
}

class _SlideContent extends StatelessWidget {
  const _SlideContent({required this.slide, required this.onBannerTap});

  final HeroSlide slide;
  final Future<void> Function(BannerItem item) onBannerTap;

  @override
  Widget build(BuildContext context) {
    return switch (slide) {
      MovieHeroSlide(:final movie) => _MovieSlide(movie: movie),
      BannerHeroSlide(:final banner) => _BannerSlide(
        banner: banner,
        onTap: () => onBannerTap(banner),
      ),
    };
  }
}

class _MovieSlide extends StatelessWidget {
  const _MovieSlide({required this.movie});

  final MovieEntity movie;

  void _open(BuildContext context) {
    if (movie.url.isNotEmpty) {
      context.push(
        '/detail',
        extra: DetailArgs(
          contentUrl: movie.url,
          preview: movie,
          // The banner's own source, for the same reason the rails carry it.
          provider: movie.provider.isNotEmpty ? movie.provider : null,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Android TV: the hero is the first thing on Home and the D-pad's natural
    // landing spot, but a bare GestureDetector cannot hold focus. No scale — a
    // full-bleed slide has nowhere to grow into. Off TV: unchanged.
    if (isTvPlatform) {
      return TvFocusable(
        onPressed: () => _open(context),
        borderRadius: 0,
        scale: 1.0,
        child: _MovieSlideContent(movie: movie),
      );
    }

    return GestureDetector(
      onTap: () => _open(context),
      child: _MovieSlideContent(movie: movie),
    );
  }
}

class _MovieSlideContent extends StatelessWidget {
  const _MovieSlideContent({required this.movie});
  final MovieEntity movie;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        _HeroArt(
          child: HomeNetworkImage(
            url: movie.thumbnail,
            borderRadius: BorderRadius.zero,
            placeholderIcon: Icons.movie_creation_outlined,
          ),
        ),
        const _SlideOverlays(),
        Positioned(
          left: 16,
          right: 16,
          bottom: _heroFoot,
          child: _MovieInfo(movie: movie),
        ),
      ],
    );
  }
}

class _BannerSlide extends StatelessWidget {
  const _BannerSlide({required this.banner, required this.onTap});

  final BannerItem banner;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final content = Stack(
      fit: StackFit.expand,
      children: [
        // The same widget the movie slide beside it uses, rather than a raw
        // CachedNetworkImage. The raw one decoded the promo art at whatever
        // size it was published at: a full-bleed hero image is the largest
        // decode on Home, and paying for it uncropped evicted the poster rails
        // from the shared image cache, which then re-decoded on the next
        // scroll.
        _HeroArt(
          child: HomeNetworkImage(
            url: banner.imageUrl,
            borderRadius: BorderRadius.zero,
            placeholderIcon: Icons.image_not_supported_outlined,
          ),
        ),
        const _SlideOverlays(),
        Positioned(
          left: 16,
          right: 16,
          bottom: _heroFoot,
          child: _BannerInfo(banner: banner),
        ),
      ],
    );

    // Same reasoning as _MovieSlide: the promo slide shares the hero pager and
    // must be a D-pad stop on TV. Off TV: unchanged.
    if (isTvPlatform) {
      return TvFocusable(
        onPressed: onTap,
        borderRadius: 0,
        scale: 1.0,
        child: content,
      );
    }

    return GestureDetector(onTap: onTap, child: content);
  }
}

class _SlideOverlays extends StatelessWidget {
  const _SlideOverlays();

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SizedBox(
            height: 340,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    AppColors.background,
                    AppColors.background.withValues(alpha: 0.94),
                    AppColors.background.withValues(alpha: 0.72),
                    AppColors.background.withValues(alpha: 0.3),
                    AppColors.background.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.2, 0.5, 0.78, 1.0],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MovieInfo extends StatelessWidget {
  const _MovieInfo({required this.movie});

  final MovieEntity movie;

  @override
  Widget build(BuildContext context) {
    final meta = movieMetaLabels(movie);
    // A phone on its side, or very large text: the name and the buttons.
    final tight =
        mobileHeroHeight(context) < 340 ||
        MediaQuery.textScalerOf(context).scale(10) > 14;
    final description = tight ? '' : movieDescription(movie);
    return Column(
      crossAxisAlignment: _heroAlign,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          movieTitle(movie),
          textAlign: _heroTextAlign,
          maxLines: tight ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: _heroTitle(context),
        ),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            meta.take(4).join('  ·  '),
            textAlign: _heroTextAlign,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (description.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            description,
            textAlign: _heroTextAlign,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 14,
              height: lineHeightFor(context, 1.25),
            ),
          ),
        ],
        // On a TV the slide itself is the button.
        if (!isTvPlatform && movie.url.isNotEmpty) ...[
          const SizedBox(height: 16),
          _HeroActions(movie: movie),
        ],
      ],
    );
  }
}

TextStyle _heroTitle(BuildContext context) => TextStyle(
  color: AppColors.textPrimary,
  fontSize: 28,
  fontWeight: FontWeight.w800,
  height: lineHeightFor(context, 1.12),
  letterSpacing: -0.5,
  shadows: const [
    Shadow(color: Colors.black54, blurRadius: 14, offset: Offset(0, 2)),
  ],
);

/// Play in the middle, saving before it, and after it everything else a poster
/// offers on a long press.
class _HeroActions extends StatelessWidget {
  const _HeroActions({required this.movie});

  final MovieEntity movie;

  @override
  Widget build(BuildContext context) {
    final provider = movie.provider.isNotEmpty ? movie.provider : null;
    final reader =
        (provider ?? getIt<HiveService>().getCurrentProvider()).opensReader;
    final plays = Edition.app.plays(
      provider ?? getIt<HiveService>().getCurrentProvider(),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 12,
      children: [
        _HeroSave(movie: movie, provider: provider),
        Flexible(
          child: TextButton.icon(
            onPressed: () {
              HapticFeedback.lightImpact();
              context.push(
                '/detail',
                extra: DetailArgs(
                  contentUrl: movie.url,
                  preview: movie,
                  provider: provider,
                  autoPlay: plays,
                ),
              );
            },
            icon: Icon(
              !plays
                  ? Icons.info_outline_rounded
                  : reader
                  ? Icons.menu_book_rounded
                  : Icons.play_arrow_rounded,
              size: plays && !reader ? 24 : 20,
            ),
            label: Text(
              (!plays
                      ? 'home.more_info'
                      : reader
                      ? 'detail.read'
                      : 'detail.play')
                  .tr(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            style: TextButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Colors.black,
              minimumSize: const Size(168, _heroButton),
              padding: const EdgeInsetsDirectional.only(start: 18, end: 24),
              shape: const StadiumBorder(),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        _HeroRound(
          icon: Icons.more_horiz_rounded,
          label: 'downloads.title_actions'.tr(),
          onTap: () =>
              showTitleActions(context, movie: movie, provider: provider),
        ),
      ],
    );
  }
}

class _HeroSave extends StatelessWidget {
  const _HeroSave({required this.movie, required this.provider});

  final MovieEntity movie;
  final String? provider;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: TitleListing.changes,
    builder: (context, _) {
      final listing = TitleListing.of(movie, provider: provider);
      // Home does not say what is in the private list.
      if (listing.isPrivate) {
        return _HeroRound(
          icon: Icons.info_outline_rounded,
          label: 'player.fault.details'.tr(),
          onTap: () => context.push(
            '/detail',
            extra: DetailArgs(
              contentUrl: movie.url,
              preview: movie,
              provider: provider,
            ),
          ),
        );
      }
      final saved = listing.isSaved;
      return _HeroRound(
        icon: saved ? Icons.check_rounded : Icons.add_rounded,
        label:
            (saved
                    ? 'detail.remove_from_my_list_action'
                    : 'detail.add_to_my_list_action')
                .tr(),
        onTap: () {
          HapticFeedback.selectionClick();
          final messenger = ScaffoldMessenger.of(context);
          saved ? listing.remove(messenger) : listing.add(messenger);
        },
      );
    },
  );
}

class _HeroRound extends StatelessWidget {
  const _HeroRound({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: label,
    constraints: const BoxConstraints.tightFor(
      width: _heroButton,
      height: _heroButton,
    ),
    style: IconButton.styleFrom(
      backgroundColor: Colors.white.withValues(alpha: 0.18),
      shape: const CircleBorder(),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    icon: Icon(icon, color: AppColors.textPrimary),
  );
}

class _BannerInfo extends StatelessWidget {
  const _BannerInfo({required this.banner});

  final BannerItem banner;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: _heroAlign,
      children: [
        Text(
          banner.title,
          textAlign: _heroTextAlign,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: _heroTitle(context),
        ),
        if (banner.subtitle != null && banner.subtitle!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            banner.subtitle!,
            textAlign: _heroTextAlign,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 14,
              height: lineHeightFor(context, 1.25),
            ),
          ),
        ],
      ],
    );
  }
}

/// Height of the mobile hero. The skeleton MUST use the same number: it used
/// to clamp to 460–580 against the real 440–480, so the whole feed jumped by up
/// to 100px the moment the banners arrived.
///
/// The floor follows the screen instead of being a flat 440. On a 667dp phone
/// that floor was taller than the 0.63 share it was meant to protect, so the
/// hero took two thirds of the first screen and the rail under it was entirely
/// below the fold — nothing on Home said there was anything to scroll to.
/// Phones tall enough for 440 to be under their 0.63 share are unaffected.
double mobileHeroHeight(BuildContext context) {
  final height = MediaQuery.sizeOf(context).height;
  return (height * 0.63).clamp(math.min(440.0, height * 0.56), 560.0);
}

class HomeBannerSkeleton extends StatelessWidget {
  const HomeBannerSkeleton({super.key, required this.topPadding});

  final double topPadding;

  @override
  Widget build(BuildContext context) {
    if (isDesktopPlatform) {
      return Padding(
        padding: EdgeInsets.fromLTRB(16, topPadding + kDesktopHeroTop, 16, 0),
        child: HomeSkeletonBox(
          width: double.infinity,
          height: desktopHeroHeight(context),
          radius: kDesktopHeroRadius,
        ),
      );
    }

    // Was a box painted in the page background colour — indistinguishable from
    // an empty screen, so the load read as "nothing is happening".
    return HomeSkeletonBox(
      width: double.infinity,
      height: mobileHeroHeight(context),
      radius: 0,
    );
  }
}
