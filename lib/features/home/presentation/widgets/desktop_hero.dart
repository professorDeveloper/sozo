import 'dart:async';

import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/extensions/provider_media_kind.dart';
import 'package:soplay/core/localization/line_height.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/core/widgets/side_scroll.dart';
import 'package:soplay/features/banners/domain/entities/banner_item.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/detail/domain/usecases/get_detail_usecase.dart';
import 'package:soplay/features/home/domain/entities/hero_slide.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/presentation/widgets/home_shared_widgets.dart';
import 'package:soplay/features/home/presentation/widgets/home_ui_helpers.dart';

const double kDesktopHeroRadius = 16;

/// Under Home's bar, over the picture.
const double kDesktopHeroTop = 68;

/// A share of the window, so that the first row of posters is on the first
/// screen: at 1366x768 all of it is.
double desktopHeroHeight(BuildContext context) =>
    (MediaQuery.sizeOf(context).height * 0.39).clamp(236.0, 420.0);

/// The computer's hero: one title at a time, changed in place.
///
/// Nothing in it moves by itself between two slides, and nothing is blurred:
/// the backdrop is the poster decoded ten pixels wide.
class DesktopHero extends StatefulWidget {
  const DesktopHero({
    super.key,
    required this.slides,
    required this.topPadding,
    required this.onBannerTap,
    required this.onPageShown,
  });

  final List<HeroSlide> slides;
  final double topPadding;
  final Future<void> Function(BannerItem item) onBannerTap;
  final ValueChanged<int> onPageShown;

  static const Duration stay = Duration(milliseconds: 12500);

  @override
  State<DesktopHero> createState() => _DesktopHeroState();
}

class _DesktopHeroState extends State<DesktopHero> {
  Timer? _timer;
  int _index = 0;
  final ValueNotifier<bool> _hover = ValueNotifier(false);
  bool _focusInside = false;

  /// What the detail endpoint said about a film whose feed came without words,
  /// by address. Asked once, however often the slide comes round.
  final Map<String, String> _descriptions = {};
  final Set<String> _asked = {};

  @override
  void initState() {
    super.initState();
    _restart();
    _describe();
  }

  @override
  void didUpdateWidget(DesktopHero old) {
    super.didUpdateWidget(old);
    if (_index >= widget.slides.length) _index = 0;
    _describe();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _hover.dispose();
    super.dispose();
  }

  void _restart() {
    _timer?.cancel();
    _timer = Timer.periodic(DesktopHero.stay, (_) {
      if (!mounted ||
          _hover.value ||
          _focusInside ||
          MediaQuery.disableAnimationsOf(context) ||
          !TickerMode.valuesOf(context).enabled) {
        return;
      }
      _show(_index + 1, byItself: true);
    });
  }

  void _show(int index, {bool byItself = false}) {
    final count = widget.slides.length;
    if (count < 2) return;
    final next = index % count;
    if (next == _index) return;
    setState(() => _index = next);
    if (!byItself) _restart();
    _describe();
    widget.onPageShown(next);
  }

  Future<void> _describe() async {
    if (_index >= widget.slides.length) return;
    final slide = widget.slides[_index];
    if (slide is! MovieHeroSlide) return;
    final movie = slide.movie;
    if (movie.url.isEmpty ||
        movie.description.trim().isNotEmpty ||
        !_asked.add(movie.url)) {
      return;
    }
    final result = await getIt<GetDetailUseCase>()(movie.url);
    if (!mounted) return;
    if (result case Success(
      :final value,
    ) when value.description.trim().isNotEmpty) {
      setState(() => _descriptions[movie.url] = value.description.trim());
    }
  }

  KeyEventResult _onDotsKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final ltr = Directionality.of(context) == TextDirection.ltr;
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowRight => ltr ? 1 : -1,
      LogicalKeyboardKey.arrowLeft => ltr ? -1 : 1,
      _ => 0,
    };
    if (step == 0) return KeyEventResult.ignored;
    _show(_index + step);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final height = desktopHeroHeight(context);
    final slide = widget.slides[_index];
    final many = widget.slides.length > 1;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        widget.topPadding + kDesktopHeroTop,
        16,
        0,
      ),
      child: MouseRegion(
        onEnter: (_) => _hover.value = true,
        onExit: (_) => _hover.value = false,
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (inside) => _focusInside = inside,
          child: SizedBox(
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 150),
                  layoutBuilder: (current, previous) => Stack(
                    fit: StackFit.expand,
                    children: [...previous, ?current],
                  ),
                  child: _Slide(
                    key: ValueKey(_index),
                    slide: slide,
                    height: height,
                    description: switch (slide) {
                      MovieHeroSlide(:final movie) =>
                        movie.description.trim().isNotEmpty
                            ? movie.description.trim()
                            : _descriptions[movie.url] ?? '',
                      BannerHeroSlide(:final banner) => banner.subtitle ?? '',
                    },
                    onBannerTap: widget.onBannerTap,
                  ),
                ),
                if (many) ...[
                  PositionedDirectional(
                    end: 20,
                    bottom: 4,
                    child: _Dots(
                      count: widget.slides.length,
                      index: _index,
                      onKey: _onDotsKey,
                      onPick: _show,
                    ),
                  ),
                  for (final forward in const [false, true])
                    PositionedDirectional(
                      start: forward ? null : 10,
                      end: forward ? 10 : null,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: ValueListenableBuilder<bool>(
                          valueListenable: _hover,
                          builder: (context, over, _) => SideArrow(
                            forward: forward,
                            size: 40,
                            shown: over,
                            onPressed: () => _show(
                              _index + (forward ? 1 : widget.slides.length - 1),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Slide extends StatelessWidget {
  const _Slide({
    super.key,
    required this.slide,
    required this.height,
    required this.description,
    required this.onBannerTap,
  });

  final HeroSlide slide;
  final double height;
  final String description;
  final Future<void> Function(BannerItem item) onBannerTap;

  void _open(BuildContext context, MovieEntity movie, {bool play = false}) {
    if (movie.url.isEmpty) return;
    context.push(
      '/detail',
      extra: DetailArgs(
        contentUrl: movie.url,
        preview: movie,
        // The banner's own source, for the same reason the rails carry it.
        provider: movie.provider.isNotEmpty ? movie.provider : null,
        autoPlay: play,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bg = AppColors.background;
    final picture = switch (slide) {
      MovieHeroSlide(:final movie) => movie.thumbnail,
      BannerHeroSlide(:final banner) => banner.imageUrl,
    };
    final poster = slide is MovieHeroSlide;
    return ClipRRect(
      borderRadius: BorderRadius.circular(kDesktopHeroRadius),
      child: ColoredBox(
        color: AppColors.surface,
        child: Stack(
          fit: StackFit.expand,
          children: [
            HomeNetworkImage(
              url: picture,
              borderRadius: BorderRadius.zero,
              placeholderIcon: Icons.movie_creation_outlined,
              memCacheWidth: poster ? 10 : null,
            ),
            // For the words: the page's own ground, so it follows the theme.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: AlignmentDirectional.centerStart,
                  end: AlignmentDirectional.centerEnd,
                  colors: [
                    bg.withValues(alpha: 0.94),
                    bg.withValues(alpha: 0.8),
                    bg.withValues(alpha: poster ? 0.35 : 0),
                  ],
                  stops: const [0, 0.45, 0.8],
                ),
              ),
            ),
            if (poster)
              PositionedDirectional(
                end: 72,
                top: 24,
                bottom: 24,
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () =>
                          _open(context, (slide as MovieHeroSlide).movie),
                      child: HomeNetworkImage(
                        url: picture,
                        borderRadius: BorderRadius.circular(10),
                        placeholderIcon: Icons.movie_creation_outlined,
                      ),
                    ),
                  ),
                ),
              ),
            PositionedDirectional(
              start: 64,
              end: poster ? height * 0.62 + 96 : 64,
              top: 16,
              bottom: 24,
              child: Align(
                alignment: AlignmentDirectional.bottomStart,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: _words(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _words(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    // What the card has room for, not what the window is called.
    final room = height / scale;
    final tall = room > 330;
    final title = switch (slide) {
      MovieHeroSlide(:final movie) => movieTitle(movie),
      BannerHeroSlide(:final banner) => banner.title,
    };
    final meta = switch (slide) {
      MovieHeroSlide(:final movie) => movieMetaLabels(movie).take(4).toList(),
      BannerHeroSlide() => const <String>[],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (meta.isNotEmpty) ...[
          Text(
            meta.join('  ·  '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
        ],
        Text(
          title,
          maxLines: room > 230 ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: tall ? 34 : 27,
            fontWeight: FontWeight.w800,
            height: lineHeightFor(context, 1.14),
            letterSpacing: -0.4,
          ),
        ),
        if (description.isNotEmpty && room > 230) ...[
          SizedBox(height: tall ? 10 : 7),
          Text(
            description,
            maxLines: tall ? 3 : 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 14,
              height: 1.45,
            ),
          ),
        ],
        SizedBox(height: tall ? 18 : 13),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: switch (slide) {
            MovieHeroSlide(:final movie) => [
              HeroButton(
                label: (_reads(movie) ? 'detail.read' : 'detail.play').tr(),
                icon: _reads(movie)
                    ? Icons.menu_book_rounded
                    : Icons.play_arrow_rounded,
                primary: true,
                onTap: () => _open(context, movie, play: true),
              ),
              HeroButton(
                label: 'home.more_info'.tr(),
                icon: Icons.info_outline_rounded,
                primary: false,
                onTap: () => _open(context, movie),
              ),
            ],
            BannerHeroSlide(:final banner) => [
              HeroButton(
                label: 'home.more_info'.tr(),
                icon: Icons.open_in_new_rounded,
                primary: true,
                onTap: () => onBannerTap(banner),
              ),
            ],
          },
        ),
      ],
    );
  }

  bool _reads(MovieEntity movie) =>
      (movie.provider.isNotEmpty
              ? movie.provider
              : getIt<HiveService>().getCurrentProvider())
          .opensReader;
}

/// One stop for the keyboard; the arrows move inside it.
class _Dots extends StatefulWidget {
  const _Dots({
    required this.count,
    required this.index,
    required this.onKey,
    required this.onPick,
  });

  final int count;
  final int index;
  final FocusOnKeyEventCallback onKey;
  final ValueChanged<int> onPick;

  @override
  State<_Dots> createState() => _DotsState();
}

class _DotsState extends State<_Dots> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    onKeyEvent: widget.onKey,
    onFocusChange: (value) => setState(() => _focused = value),
    child: ValueListenableBuilder<bool>(
      valueListenable: DesktopInput.byKeyboard,
      builder: (context, byKeyboard, _) => DecoratedBox(
        decoration: ShapeDecoration(
          shape: StadiumBorder(
            side: BorderSide(
              color: _focused && byKeyboard
                  ? AppColors.textPrimary
                  : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < widget.count; i++)
                Semantics(
                  button: true,
                  selected: i == widget.index,
                  label: MaterialLocalizations.of(
                    context,
                  ).tabLabel(tabIndex: i + 1, tabCount: widget.count),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => widget.onPick(i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 9,
                        ),
                        child: SizedBox(
                          width: i == widget.index ? 18 : 7,
                          height: 7,
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              shape: const StadiumBorder(),
                              color: i == widget.index
                                  ? AppColors.textPrimary
                                  : Colors.white.withValues(alpha: 0.4),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The hero's two capsules: white for the one thing to do, translucent for the
/// other.
class HeroButton extends StatefulWidget {
  const HeroButton({
    super.key,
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
  State<HeroButton> createState() => _HeroButtonState();
}

class _HeroButtonState extends State<HeroButton> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final primary = widget.primary;
    final ink = primary ? Colors.black : Colors.white;
    return Semantics(
      button: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _over = true),
        onExit: (_) => setState(() => _over = false),
        child: KeyboardFocusable(
          onPressed: widget.onTap,
          builder: (context, ring) => GestureDetector(
            onTap: widget.onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 42),
              padding: EdgeInsetsDirectional.only(
                start: primary ? 16 : 14,
                end: primary ? 22 : 18,
              ),
              decoration: ShapeDecoration(
                color: Colors.white.withValues(
                  alpha: primary ? (_over ? 0.86 : 1) : (_over ? 0.26 : 0.16),
                ),
                shape: const StadiumBorder(),
              ),
              foregroundDecoration: ShapeDecoration(
                shape: StadiumBorder(
                  side: BorderSide(
                    color: ring ? AppColors.primary : Colors.transparent,
                    width: 2.5,
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(widget.icon, color: ink, size: primary ? 23 : 19),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
