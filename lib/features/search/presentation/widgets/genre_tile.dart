import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import 'package:soplay/core/localization/line_height.dart';
import 'package:soplay/core/network/image_headers.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/tv/tv.dart';
import 'package:soplay/features/detail/domain/genre_page.dart';

/// A genre as a card: its colour, its name, and one of its covers leaning in
/// from the corner.
///
/// The cover used to fill the card, and a poster has the film's own title
/// painted across it: "Action" stood on the words JOHN WICK and neither could
/// be read. Small and whole, it reads as a poster again.
class GenreTile extends StatelessWidget {
  const GenreTile({
    super.key,
    required this.label,
    required this.genre,
    required this.image,
    required this.onTap,
    this.labelSize = 15,
  });

  final String label;

  /// The genre as its source names it: what the colour is chosen by.
  final String genre;
  final String image;
  final VoidCallback onTap;
  final double labelSize;

  static const double radius = 16;

  @override
  Widget build(BuildContext context) {
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: genreGradient(genre)),
        child: LayoutBuilder(
          builder: (context, box) {
            final cover = box.maxHeight * 0.62;
            return Stack(
              fit: StackFit.expand,
              children: [
                if (image.isNotEmpty)
                  PositionedDirectional(
                    end: -cover * 0.12,
                    bottom: -cover * 0.22,
                    width: cover,
                    height: cover * 1.5,
                    child: _Cover(image: image, width: cover),
                  ),
                PositionedDirectional(
                  top: 12,
                  start: 14,
                  end: image.isEmpty ? 14 : cover * 0.98,
                  bottom: 10,
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: labelSize,
                      fontWeight: FontWeight.w700,
                      height: lineHeightFor(context, 1.15),
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (isTvPlatform) {
      return TvFocusable(onPressed: onTap, borderRadius: radius, child: card);
    }
    return HoverTap(
      onTap: onTap,
      haptic: true,
      borderRadius: radius,
      child: card,
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.image, required this.width});

  final String image;
  final double width;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle:
        (Directionality.of(context) == TextDirection.rtl ? -1 : 1) *
        math.pi /
        13,
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(
            color: Color(0x59000000),
            blurRadius: 10,
            offset: Offset(-2, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: CachedNetworkImage(
          imageUrl: image,
          httpHeaders: posterImageHeaders(image),
          fit: BoxFit.cover,
          memCacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
              .ceil(),
          filterQuality: FilterQuality.medium,
          fadeInDuration: const Duration(milliseconds: 220),
          errorWidget: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    ),
  );
}

/// A genre's own colour: always the same one for the same genre, and a plain
/// dark card for a name it does not know.
LinearGradient genreGradient(String genre) {
  final slug = genreSlug(genre);
  final hue =
      _hues[slug] ??
      _hues.entries
          .where((e) => slug.startsWith('${e.key}-'))
          .firstOrNull
          ?.value;
  Color shade(double saturation, double lightness) =>
      HSLColor.fromAHSL(1, hue!, saturation, lightness).toColor();
  return LinearGradient(
    begin: AlignmentDirectional.topStart,
    end: AlignmentDirectional.bottomEnd,
    colors: hue == null
        ? const [Color(0xFF2E2E31), Color(0xFF1F1F21)]
        : [shade(0.42, 0.34), shade(0.5, 0.18)],
  );
}

const Map<String, double> _hues = {
  'action': 8,
  'adventure': 30,
  'animation': 204,
  'anime': 204,
  'comedy': 42,
  'crime': 220,
  'documentary': 164,
  'drama': 268,
  'family': 96,
  'fantasy': 250,
  'history': 24,
  'horror': 0,
  'kids': 186,
  'mahou-shoujo': 324,
  'mecha': 212,
  'music': 312,
  'mystery': 232,
  'psychological': 292,
  'reality': 178,
  'romance': 340,
  'sci-fi': 192,
  'science-fiction': 192,
  'slice-of-life': 150,
  'sports': 128,
  'supernatural': 280,
  'thriller': 240,
  'war': 74,
  'western': 18,
};
