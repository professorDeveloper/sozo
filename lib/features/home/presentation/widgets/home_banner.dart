import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';
import 'package:soplay/features/home/presentation/widgets/title_actions.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/extensions/provider_media_kind.dart';
import 'package:soplay/core/localization/line_height.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/tv/tv.dart';
import 'package:soplay/features/detail/domain/usecases/get_detail_usecase.dart';
import 'package:soplay/features/banners/domain/entities/banner_item.dart';
import 'package:soplay/features/banners/presentation/bloc/banners_bloc.dart';
import 'package:soplay/features/banners/presentation/open_banner.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/home/domain/entities/hero_slide.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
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
    // Desktop uses its own Akuse-style carousel with its own controller/timer.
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
      return _DesktopBanner(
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
        colors: [Color(0xBB000000), Color(0x00000000)],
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
                  autoPlay: true,
                ),
              );
            },
            icon: Icon(
              reader ? Icons.menu_book_rounded : Icons.play_arrow_rounded,
              size: reader ? 20 : 24,
            ),
            label: Text(
              (reader ? 'detail.read' : 'detail.play').tr(),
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

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: AppColors.textPrimary,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
// Desktop banner — Sozo-Desktop / Akuse style: rounded 450px card, blurred
// Ken Burns backdrop, crisp right poster, Play + More Info buttons. Both
// movie and CMS-banner slides are supported.
// ─────────────────────────────────────────────────────────────────────────

const double _kDesktopBannerHeight = 450.0;
const double _kDesktopBannerRadius = 18.0;

class _DesktopBanner extends StatefulWidget {
  const _DesktopBanner({
    required this.slides,
    required this.topPadding,
    required this.onBannerTap,
    required this.onPageShown,
  });

  final List<HeroSlide> slides;
  final double topPadding;
  final Future<void> Function(BannerItem item) onBannerTap;
  final ValueChanged<int> onPageShown;

  @override
  State<_DesktopBanner> createState() => _DesktopBannerState();
}

class _DesktopBannerState extends State<_DesktopBanner> {
  late final PageController _ctrl;
  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = PageController();
    _startAutoPlay();
  }

  void _startAutoPlay() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 12500), () {
      if (!mounted || !_ctrl.hasClients || widget.slides.length < 2) return;
      final next = (_index + 1) % widget.slides.length;
      _ctrl.animateToPage(
        next,
        duration: const Duration(milliseconds: 800),
        curve: Curves.easeInOut,
      );
      _startAutoPlay();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(24, widget.topPadding + 72, 24, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: _kDesktopBannerHeight,
            // No drop shadow: the slide already dissolves its edges into the
            // page background (see _EdgeBlend), so a shadow would fight that and
            // make the hero read as a card floating above the feed.
            child: PageView.builder(
              controller: _ctrl,
              itemCount: widget.slides.length,
              onPageChanged: (i) {
                setState(() => _index = i);
                widget.onPageShown(i);
              },
              itemBuilder: (_, i) => _DesktopSlide(
                slide: widget.slides[i],
                onBannerTap: widget.onBannerTap,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(widget.slides.length, (i) {
              final active = i == _index;
              return GestureDetector(
                onTap: () => _ctrl.animateToPage(
                  i,
                  duration: const Duration(milliseconds: 600),
                  curve: Curves.easeInOut,
                ),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOut,
                  width: active ? 22 : 8,
                  height: 8,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: active ? AppColors.textPrimary : AppColors.textHint,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _DesktopSlide extends StatefulWidget {
  const _DesktopSlide({required this.slide, required this.onBannerTap});

  final HeroSlide slide;
  final Future<void> Function(BannerItem item) onBannerTap;

  @override
  State<_DesktopSlide> createState() => _DesktopSlideState();
}

class _DesktopSlideState extends State<_DesktopSlide>
    with TickerProviderStateMixin {
  late final AnimationController _in;
  late final AnimationController _kb;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slideAnim;
  late final Animation<double> _zoom;

  // The home feed ships movies without a synopsis; VidAPI returns it from the
  // detail endpoint, so fetch it lazily for the banner text.
  String _desc = '';

  Future<void> _fetchDesc(MovieEntity movie) async {
    if (movie.url.isEmpty) return;
    final result = await getIt<GetDetailUseCase>()(movie.url);
    if (!mounted) return;
    if (result case Success(:final value)) {
      if (value.description.trim().isNotEmpty) {
        setState(() => _desc = value.description);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    final slide = widget.slide;
    if (slide is MovieHeroSlide) {
      _desc = slide.movie.description.trim();
      if (_desc.isEmpty) _fetchDesc(slide.movie);
    }
    _in = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _opacity = CurvedAnimation(parent: _in, curve: Curves.easeOut);
    _slideAnim = Tween<Offset>(
      begin: const Offset(0.04, 0),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _in, curve: Curves.easeOut));
    _kb = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
    _zoom = Tween<double>(
      begin: 1.05,
      end: 1.16,
    ).animate(CurvedAnimation(parent: _kb, curve: Curves.easeOut));
    _kb.forward();
    Future.delayed(const Duration(milliseconds: 250), () {
      if (mounted) _in.forward();
    });
  }

  @override
  void dispose() {
    _in.dispose();
    _kb.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slide = widget.slide;
    final isBanner = slide is BannerHeroSlide;
    final backdrop = switch (slide) {
      MovieHeroSlide(:final movie) => movie.thumbnail,
      BannerHeroSlide(:final banner) => banner.imageUrl,
    };

    return ClipRRect(
      borderRadius: BorderRadius.circular(_kDesktopBannerRadius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Backdrop: blurred poster (movie) or crisp wide image (banner).
          AnimatedBuilder(
            animation: _zoom,
            builder: (_, child) =>
                Transform.scale(scale: _zoom.value, child: child),
            child: isBanner
                ? HomeNetworkImage(
                    url: backdrop,
                    borderRadius: BorderRadius.zero,
                    placeholderIcon: Icons.movie_creation_outlined,
                  )
                // The most expensive thing the home screen draws, and it is
                // drawn on desktop alone.
                //
                // The filter is the child of an AnimatedBuilder whose
                // Transform matrix changes on every frame of a 14 s zoom that
                // autoplay restarts before it finishes. The engine's raster
                // cache keys on that matrix, so it can never reuse the
                // filtered layer: a sigma-22 Gaussian ran across the full
                // banner — on a 1920 window that is most of a million pixels —
                // for every frame the app was open, from the first second.
                //
                // Blurring a small picture instead of a large one costs a
                // fraction and looks the same. The backdrop is stretched about
                // twelve times from this decode, and an upscale of that size
                // is itself a blur; the sigma left on top only has to take the
                // edge off, so the Gaussian's radius — which is where a
                // separable blur's cost lives — drops from 22 to 6. The 25%
                // black scrim painted over it hides what little difference
                // remains.
                : ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                    child: HomeNetworkImage(
                      url: backdrop,
                      borderRadius: BorderRadius.zero,
                      placeholderIcon: Icons.movie_creation_outlined,
                      memCacheWidth: 160,
                    ),
                  ),
          ),
          const Positioned.fill(child: ColoredBox(color: Color(0x40000000))),
          // Crisp poster on the right (movie slides only).
          if (!isBanner)
            Positioned(
              right: 40,
              top: 34,
              bottom: 34,
              child: FadeTransition(
                opacity: _opacity,
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: HomeNetworkImage(
                      url: backdrop,
                      borderRadius: BorderRadius.zero,
                      placeholderIcon: Icons.movie_creation_outlined,
                    ),
                  ),
                ),
              ),
            ),
          // Scrims for text legibility. Same rule as _EdgeBlend directly
          // below: every stop is the page background at some opacity, so the
          // scrim follows the theme instead of freezing at #181818.
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    AppColors.background.withValues(alpha: 0.949),
                    AppColors.background.withValues(alpha: 0.8),
                    AppColors.background.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.42, 0.72],
                ),
              ),
            ),
          ),
          const Positioned.fill(child: _EdgeBlend()),
          // Content.
          Positioned(
            left: 34,
            right: 34,
            bottom: 30,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: FadeTransition(
                  opacity: _opacity,
                  child: SlideTransition(
                    position: _slideAnim,
                    child: _content(context, slide),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(BuildContext context, HeroSlide slide) {
    switch (slide) {
      case MovieHeroSlide(:final movie):
        final meta = movieMetaLabels(movie);
        final desc = _desc;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (meta.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: meta.take(4).map((m) => _MetaChip(label: m)).toList(),
              ),
            const SizedBox(height: 12),
            Text(
              movieTitle(movie),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 34,
                fontWeight: FontWeight.w900,
                height: lineHeightFor(context, 1.12),
                letterSpacing: -0.5,
                shadows: [
                  Shadow(
                    color: Colors.black,
                    blurRadius: 6,
                    offset: Offset(1, 1),
                  ),
                ],
              ),
            ),
            if (desc.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                desc,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14.5,
                  height: 1.5,
                ),
              ),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                _BannerButton(
                  label: 'player.play'.tr(),
                  icon: Icons.play_arrow_rounded,
                  primary: true,
                  onTap: () => _openMovie(context, movie),
                ),
                const SizedBox(width: 10),
                _BannerButton(
                  label: 'home.more_info'.tr(),
                  icon: Icons.info_outline_rounded,
                  primary: false,
                  onTap: () => _openMovie(context, movie),
                ),
              ],
            ),
          ],
        );
      case BannerHeroSlide(:final banner):
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              banner.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 34,
                fontWeight: FontWeight.w900,
                height: lineHeightFor(context, 1.12),
                letterSpacing: -0.5,
                shadows: [
                  Shadow(
                    color: Colors.black,
                    blurRadius: 6,
                    offset: Offset(1, 1),
                  ),
                ],
              ),
            ),
            if (banner.subtitle != null && banner.subtitle!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                banner.subtitle!,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14.5,
                  height: 1.5,
                ),
              ),
            ],
            const SizedBox(height: 18),
            _BannerButton(
              label: 'home.more_info'.tr(),
              icon: Icons.open_in_new_rounded,
              primary: true,
              onTap: () => widget.onBannerTap(banner),
            ),
          ],
        );
    }
  }

  void _openMovie(BuildContext context, MovieEntity movie) {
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
}

/// Dissolves the card's four edges into the page background instead of ending
/// them on a hard rectangle — the bottom carries the most, so the hero reads as
/// part of the feed rather than a poster pasted on top of it.
class _EdgeBlend extends StatelessWidget {
  const _EdgeBlend();

  /// Every stop is the page background at some opacity — that is the whole
  /// trick, the card fades into whatever the feed sits on. So they are derived
  /// from [AppColors.background] rather than written as literals: under AMOLED
  /// the feed is true black, and a hard-coded #181818 edge would leave a grey
  /// halo glowing around the hero.
  @override
  Widget build(BuildContext context) {
    final bg = AppColors.background;
    final clear = bg.withValues(alpha: 0.0);
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Bottom: the card doesn't end, it dissolves into the feed.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [bg, bg.withValues(alpha: 0.8), clear],
                stops: const [0.0, 0.14, 0.5],
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: 72,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerRight,
                  end: Alignment.centerLeft,
                  colors: [bg.withValues(alpha: 0.8), clear],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 56,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [bg.withValues(alpha: 0.702), clear],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 56,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [bg.withValues(alpha: 0.6), clear],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BannerButton extends StatefulWidget {
  const _BannerButton({
    required this.label,
    required this.icon,
    required this.onTap,
    required this.primary,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool primary;

  @override
  State<_BannerButton> createState() => _BannerButtonState();
}

class _BannerButtonState extends State<_BannerButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final primary = widget.primary;
    // Play stays white — it sits on artwork and needs the highest contrast
    // there is. The second action is where the accent belongs: tinted glass,
    // so the row says which theme is on without ever fighting the poster.
    final bg = primary
        ? Colors.white
        : AppColors.primary.withValues(alpha: _hover ? 0.46 : 0.30);
    final fg = primary ? Colors.black : Colors.white;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hover ? 1.05 : 1.0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          child: Container(
            height: 46,
            padding: EdgeInsets.symmetric(horizontal: primary ? 24 : 20),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, color: fg, size: primary ? 24 : 20),
                const SizedBox(width: 7),
                Text(
                  widget.label,
                  style: TextStyle(
                    color: fg,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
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
        padding: EdgeInsets.fromLTRB(24, topPadding + 72, 24, 22),
        child: const HomeSkeletonBox(
          width: double.infinity,
          height: _kDesktopBannerHeight,
          radius: _kDesktopBannerRadius,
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
