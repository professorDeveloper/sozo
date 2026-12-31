import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/presentation/widgets/home_shared_widgets.dart';

/// A title's artwork over the whole page, trailing a little behind the swipe.
class TonightArt extends StatelessWidget {
  const TonightArt({
    super.key,
    required this.movie,
    required this.pages,
    required this.index,
    required this.wide,
  });

  final MovieEntity movie;
  final PageController pages;
  final int index;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final art = RepaintBoundary(child: _picture());
    if (MediaQuery.disableAnimationsOf(context)) return art;
    return ClipRect(
      child: Flow(
        delegate: _Trailing(
          pages: pages,
          index: index,
          rtl: Directionality.of(context) == TextDirection.rtl,
        ),
        children: [art],
      ),
    );
  }

  Widget _picture() {
    final banner = movie.banner ?? '';
    final poster = movie.thumbnail ?? '';
    if (wide && banner.isEmpty && poster.isNotEmpty) return _onItsSide(poster);
    return _image(wide || poster.isEmpty ? banner : poster);
  }

  /// No wide picture: the poster itself, over a blur of it.
  static Widget _onItsSide(String poster) => Stack(
    fit: StackFit.expand,
    children: [
      // Stretched from ten pixels it is as soft, and free to draw.
      if (isDesktopPlatform)
        _image(poster, width: 10)
      else
        ImageFiltered(
          imageFilter: ImageFilter.blur(
            sigmaX: 24,
            sigmaY: 24,
            tileMode: TileMode.mirror,
          ),
          child: _image(poster, width: 160),
        ),
      const ColoredBox(color: Color(0x66000000)),
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 116, 64, 40),
          child: AspectRatio(
            aspectRatio: 2 / 3,
            child: _image(poster, radius: 20),
          ),
        ),
      ),
    ],
  );

  static Widget _image(String url, {int? width, double radius = 0}) =>
      HomeNetworkImage(
        url: url,
        borderRadius: BorderRadius.circular(radius),
        placeholderIcon: Icons.movie_creation_outlined,
        memCacheWidth: width,
      );
}

class _Trailing extends FlowDelegate {
  _Trailing({required this.pages, required this.index, required this.rtl})
    : super(repaint: pages);

  final PageController pages;
  final int index;
  final bool rtl;

  @override
  void paintChildren(FlowPaintingContext context) {
    var dx = 0.0;
    if (pages.hasClients && pages.position.haveDimensions) {
      final off = ((pages.page ?? index) - index).clamp(-1.0, 1.0);
      dx = off * context.size.width * (rtl ? -0.3 : 0.3);
    }
    context.paintChild(0, transform: Matrix4.translationValues(dx, 0, 0));
  }

  @override
  bool shouldRepaint(_Trailing old) =>
      old.pages != pages || old.index != index || old.rtl != rtl;
}

/// What keeps the words and buttons readable over any artwork.
class TonightShade extends StatelessWidget {
  const TonightShade({super.key, required this.wide});

  final bool wide;

  static Color get _dark => AppColors.background;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Stack(
      fit: StackFit.expand,
      children: [
        const _Shade(
          begin: Alignment.topCenter,
          end: Alignment.center,
          colors: [Color(0xB3000000), Color(0x00000000)],
          stops: [0, 0.8],
        ),
        _Shade(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            _dark.withValues(alpha: wide ? 0.8 : 1),
            _dark.withValues(alpha: wide ? 0.5 : 0.88),
            _dark.withValues(alpha: wide ? 0.2 : 0.5),
            _dark.withValues(alpha: 0),
          ],
          stops: const [0, 0.24, 0.42, 0.6],
        ),
        if (wide)
          _Shade(
            begin: AlignmentDirectional.centerStart,
            end: AlignmentDirectional.centerEnd,
            colors: [_dark.withValues(alpha: 0.9), _dark.withValues(alpha: 0)],
            stops: const [0, 0.62],
          ),
      ],
    ),
  );
}

class _Shade extends StatelessWidget {
  const _Shade({
    required this.begin,
    required this.end,
    required this.colors,
    this.stops,
  });

  final AlignmentGeometry begin;
  final AlignmentGeometry end;
  final List<Color> colors;
  final List<double>? stops;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: begin,
        end: end,
        colors: colors,
        stops: stops,
      ),
    ),
  );
}

/// Up to three posters held like a hand of cards.
class TonightFan extends StatelessWidget {
  const TonightFan({super.key, required this.posters, required this.height});

  final List<String> posters;
  final double height;

  @override
  Widget build(BuildContext context) {
    final shown = posters.take(3).toList();
    final width = height * 2 / 3;
    final step = width * 0.55;
    return ExcludeSemantics(
      child: SizedBox(
        width: width * 1.2 + step * (shown.length - 1),
        height: height * 1.1,
        child: Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [
            // The first one last, so that it lies on top.
            for (var i = shown.length - 1; i >= 0; i--)
              PositionedDirectional(
                start: width * 0.1 + step * i,
                child: Transform.rotate(
                  angle:
                      (i - (shown.length - 1) / 2) *
                      0.09 *
                      (Directionality.of(context) == TextDirection.rtl
                          ? -1
                          : 1),
                  child: SizedBox(
                    width: width,
                    height: height,
                    child: HomeNetworkImage(
                      url: shown[i],
                      borderRadius: BorderRadius.circular(height * 0.11),
                      placeholderIcon: Icons.movie_outlined,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
