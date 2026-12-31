import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:soplay/features/detail/presentation/widgets/poster_in_memory.dart';
import 'package:soplay/core/ui/decode_width.dart';
import 'package:soplay/core/localization/line_height.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/network/image_headers.dart';
import 'package:soplay/core/trailer/trailer_query.dart';
import 'package:soplay/core/widgets/poster_hero.dart';
import 'package:soplay/features/detail/presentation/widgets/hero_trailer_preview.dart';

class DetailHeroBackground extends StatelessWidget {
  const DetailHeroBackground({
    super.key,
    required this.thumbnail,
    required this.title,
    this.preview,
    this.banner,
    this.heroTag,
    this.trailerQuery,
    this.trailerActive = false,
  });

  final String? thumbnail;

  /// The poster the page was opened from: shown while [thumbnail] loads and
  /// in its place when it does not.
  final String? preview;

  /// The wide still. A poster in a wide, low header is a strip of itself.
  final String? banner;
  final String title;

  /// Matches the tag on the poster that was tapped, so the image flies here
  /// rather than the page appearing from nothing. Null when there is nothing
  /// to fly from — a deeplink, a search result, the player.
  final String? heroTag;

  /// What to look up for the preview that plays over the poster once the page
  /// has settled. Null only on the skeletons — a placeholder has no title to
  /// look anything up by. Whether the title HAS a trailer is answered later,
  /// by the preview itself, which draws nothing until it has one.
  final TrailerQuery? trailerQuery;

  /// Whether the header is on screen. The preview stops when it is not.
  final bool trailerActive;

  @override
  Widget build(BuildContext context) {
    final trailer = trailerQuery;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Only the image travels; the gradients and the title stay with the
        // page. A gradient in flight is a dark rectangle sliding across the
        // screen, and a title in flight is text scaling from 9pt to 26pt.
        //
        // A point short of the foot: where the height is not whole pixels, the
        // artwork's edge showed through the scrim as a bright line.
        Padding(
          padding: const EdgeInsets.only(bottom: 1),
          child: _Bloom(
            child: Stack(
              fit: StackFit.expand,
              children: [
                PosterHero(
                  tag: heroTag,
                  url: thumbnail,
                  child: _ThumbnailImage(url: thumbnail, preview: preview),
                ),
                _WideBanner(url: banner),
              ],
            ),
          ),
        ),
        // Between the poster and the furniture, and NOT inside the PosterHero:
        // what flies is the poster the viewer tapped, not a video.
        if (trailer != null)
          HeroTrailerPreview(
            query: trailer,
            active: trailerActive,
            over: (_, mute) => _overlay(context, mute),
          )
        else
          _overlay(context, null),
      ],
    );
  }

  Widget _overlay(BuildContext context, Widget? mute) {
    final text = title.trim();
    return _HeroOverlayFade(
      hasFlight: heroTag != null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment(0, 0.4),
                colors: [Color(0xCC000000), Color(0x00000000)],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 240,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  // The page's own colour at falling strength: the poster
                  // dissolves into the page, and the title still stands on
                  // the picture.
                  colors: [
                    AppColors.background,
                    AppColors.background.withValues(alpha: 0.82),
                    AppColors.background.withValues(alpha: 0.5),
                    AppColors.background.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.2, 0.5, 1.0],
                ),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 20,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (mute != null)
                  Align(alignment: AlignmentDirectional.centerEnd, child: mute),
                Semantics(
                  header: true,
                  child: Text(
                    text,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: text.length > 60
                          ? 20
                          : text.length > 34
                          ? 23
                          : 26,
                      fontWeight: FontWeight.w900,
                      height: lineHeightFor(context, 1.15),
                      letterSpacing: -0.3,
                      shadows: const [
                        Shadow(
                          color: Colors.black87,
                          blurRadius: 20,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ThumbnailImage extends StatelessWidget {
  const _ThumbnailImage({required this.url, this.preview});
  final String? url;
  final String? preview;

  /// [shape] is the width over the height such artwork usually has. The decode
  /// is set by height, so a picture that is wider than that stays sharp.
  static Widget _image(
    String url,
    Widget Function() otherwise, {
    double shape = 2 / 3,
  }) => LayoutBuilder(
    builder: (context, box) => CachedNetworkImage(
      imageUrl: url,
      // The same headers the grid sent. A poster the host served to one
      // widget and refused to the other is a header the hero flies into
      // and then loses.
      httpHeaders: posterImageHeaders(url),
      memCacheHeight: decodeWidthFor(
        math.max(box.maxHeight, box.maxWidth / shape),
        MediaQuery.devicePixelRatioOf(context),
      ),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      // Faces are in the upper part of a poster, which is what a header
      // wider than the poster would otherwise crop away.
      alignment: _faces,
      fadeInDuration: const Duration(milliseconds: 240),
      fadeInCurve: Curves.easeOut,
      placeholder: (_, _) => _held(url) ?? otherwise(),
      errorWidget: (_, _, _) => otherwise(),
    ),
  );

  static const _faces = Alignment(0, -0.4);

  /// The poster as the card that was tapped has decoded it: small, but there
  /// on the first frame.
  static Widget? _held(String url) {
    final image = posterInMemory(url);
    if (image == null) return null;
    return Image(
      image: image,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      alignment: _faces,
      excludeFromSemantics: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final main = url;
    final first = preview;
    Widget none() => const _NoPoster();
    Widget opened() => first == null || first.isEmpty || first == main
        ? none()
        : _image(first, none);
    return main == null || main.isEmpty ? opened() : _image(main, opened);
  }
}

/// Over the poster, which is what shows until the banner loads or if it never
/// does.
class _WideBanner extends StatelessWidget {
  const _WideBanner({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final banner = url;
    if (banner == null || banner.isEmpty) return const SizedBox.shrink();
    Widget poster() => const SizedBox.shrink();
    return LayoutBuilder(
      builder: (_, box) => box.maxWidth > box.maxHeight * 1.2
          ? _ThumbnailImage._image(banner, poster, shape: 16 / 9)
          : poster(),
    );
  }
}

/// No artwork, or none yet. Quiet on purpose: it is also what stands there
/// for the moment a poster takes to load.
class _NoPoster extends StatelessWidget {
  const _NoPoster();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [
          Color.alphaBlend(
            AppColors.primary.withValues(alpha: 0.22),
            AppColors.surfaceVariant,
          ),
          AppColors.surfaceVariant,
          AppColors.background,
        ],
        stops: const [0, 0.45, 1],
      ),
    ),
  );
}

/// Fades the header's furniture in along the incoming route's animation.
///
/// The curve is deliberately late and short — nothing for the first 45% of the
/// transition, then a quick fade. That window is roughly how long the poster
/// takes to cross, so the gradients and the title appear once it has arrived
/// rather than hanging over the space it is heading for.
///
/// Falls back to fully visible when there is no route animation to read (the
/// first route, a test, an embedded use): a hidden overlay is a worse failure
/// than an unanimated one.
///
/// Stateful only so the [CurvedAnimation] can be disposed. Built inside
/// `build` it looked harmless, but its constructor attaches a status listener
/// to the parent unconditionally and only `dispose()` detaches it — so every
/// rebuild left another listener on the route's animation, for the life of
/// the route, three at a time in this widget.
class _HeroOverlayFade extends StatefulWidget {
  const _HeroOverlayFade({required this.hasFlight, required this.child});

  /// Whether a poster is actually flying into this header.
  ///
  /// The delay is justified entirely by the poster's crossing time, and there
  /// are 21 `DetailArgs(...)` call sites in the app of which exactly one
  /// passes a tag. So on every deeplink, search result, related card and
  /// player hand-off, this was holding the scrims and the 26pt title at zero
  /// for the first 45% of the transition for no reason — a bare unscrimmed
  /// untitled image for half the animation, then furniture popping on over a
  /// page that had already settled. It also skips an ancestor walk that
  /// otherwise runs on the no-flight path.
  final bool hasFlight;

  final Widget child;

  @override
  State<_HeroOverlayFade> createState() => _HeroOverlayFadeState();
}

class _HeroOverlayFadeState extends State<_HeroOverlayFade> {
  CurvedAnimation? _curve;
  Animation<double>? _parent;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Same gate as [_Bloom], for the same reason and on the same animation:
    // on iOS the route is a Cupertino page, so this controller runs backwards
    // under an edge-swipe and the scrims fade out as the finger moves — the
    // header's gradients measurably gone by about halfway through a drag the
    // user may still abandon. The arrival fade belongs to arriving.
    final animation = widget.hasFlight && _Bloom.runsHere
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

/// The artwork sharpens into place as the page arrives.
///
/// Along the incoming route's animation the image starts blurred and a little
/// larger, and resolves to sharp at full size — a photograph pulling into
/// focus, the same beat as the page rising under it. Nothing once the route
/// has settled: the filter is only in the tree for the run, so a page being
/// scrolled or revisited paints a plain image.
///
/// ## Off on iOS
///
/// This reads `ModalRoute.of(context)?.animation`, and on iOS that animation is
/// not only the arrival. (On Android it is the same object the bloom
/// transition is handed — `CustomTransitionPage` passes `route.animation`
/// straight into its `transitionsBuilder` — so there is no contrast to draw
/// there; the difference is entirely what the route does with it.)
/// `_bloomPage` in `app_router.dart` hands iOS the platform page so
/// the edge swipe survives, and a Cupertino route's back gesture drives that
/// same animation controller backwards as the finger moves. Ungated, dragging
/// in from the left edge blurs and grows the poster under the thumb, frame by
/// frame, at 18px of blur across the largest image on the screen — a beat that
/// belongs to arriving, played over a gesture that is leaving, and one iOS
/// does not draw that way anywhere else.
///
/// So the gate is [defaultTargetPlatform], deliberately the same check
/// `_bloomPage` makes to choose the page type: the two decisions are one
/// decision, and if they ever disagree the platform that gets the Cupertino
/// page is the platform that gets the blur on its back swipe.
class _Bloom extends StatefulWidget {
  const _Bloom({required this.child});

  final Widget child;

  static const double _blur = 18;
  static const double _grow = 0.10;

  /// True wherever the route animation means "arriving" and nothing else.
  ///
  /// Read by [_HeroOverlayFade] too: both ride the route animation, so both
  /// have to be off on exactly the platforms where it is also the back
  /// gesture, and one getter is how they stay that way.
  static bool get runsHere => defaultTargetPlatform != TargetPlatform.iOS;

  @override
  State<_Bloom> createState() => _BloomState();
}

class _BloomState extends State<_Bloom> {
  Animation<double>? _parent;
  CurvedAnimation? _curve;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also skips the ancestor walk on the platform that has no use for the
    // answer.
    final animation = _Bloom.runsHere
        ? ModalRoute.of(context)?.animation
        : null;
    if (identical(animation, _parent)) return;
    _curve?.dispose();
    _parent = animation;
    _curve = animation == null
        ? null
        : CurvedAnimation(
            parent: animation,
            curve: const Cubic(0.05, 0.7, 0.1, 1.0),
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
    if (curve == null || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    // The same tree before, during and after the run — only the numbers
    // change. Swapping the filter out at the end would remount the image
    // under it, and a poster that blinks as it lands undoes the landing.
    return AnimatedBuilder(
      animation: curve,
      child: widget.child,
      builder: (context, child) {
        final t = curve.value;
        final sigma = _Bloom._blur * (1 - t);
        return ClipRect(
          child: Transform.scale(
            scale: 1 + _Bloom._grow * (1 - t),
            child: ImageFiltered(
              enabled: sigma > 0.1,
              imageFilter: ImageFilter.blur(
                sigmaX: sigma,
                sigmaY: sigma,
                tileMode: TileMode.clamp,
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// The poster's colours, faint, behind the block under it: glass over a flat
/// black page has nothing to show.
///
/// The artwork decoded a few pixels wide and stretched, which is a blur that
/// costs nothing to scroll.
class DetailGlow extends StatelessWidget {
  const DetailGlow({super.key, required this.thumbnail, required this.child});

  final String? thumbnail;
  final Widget child;

  static const double _height = 340;
  static const int _pixels = 10;

  @override
  Widget build(BuildContext context) {
    final url = thumbnail;
    if (url == null || url.isEmpty) return child;
    final page = AppColors.background;
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: _height,
          child: IgnorePointer(
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  // Dark enough that grey words read over a white poster's glow.
                  colors: [page, page.withValues(alpha: 0.8), page],
                  stops: const [0, 0.38, 1],
                ),
              ),
              child: CachedNetworkImage(
                imageUrl: url,
                httpHeaders: posterImageHeaders(url),
                memCacheWidth: _pixels,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.high,
                fadeInDuration: const Duration(milliseconds: 400),
                placeholder: (_, _) => const SizedBox.shrink(),
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}
