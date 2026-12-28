import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/network/image_headers.dart';
import 'package:soplay/core/theme/app_colors.dart';

/// A card in the page: a clear fill with a rim, washed with the colours of the
/// picture it is about.
///
/// Not glass. Glass is for what floats over moving content, and over a flat
/// page it is only a grey box that costs a shader. The wash is the picture
/// itself, ten pixels wide and stretched.
class TintedCard extends StatelessWidget {
  const TintedCard({
    super.key,
    required this.imageUrl,
    required this.child,
    this.radius = 20,
  });

  /// A saved copy on the phone gives no wash.
  final String? imageUrl;
  final Widget child;
  final double radius;

  static const int _pixels = 10;

  /// Dark enough under the words for a white poster.
  static const double _shade = 0.7;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: shape,
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: ColoredBox(color: Colors.white.withValues(alpha: 0.06)),
            ),
            if (url != null && url.startsWith('http'))
              Positioned.fill(
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    color: AppColors.background.withValues(alpha: _shade),
                  ),
                  child: CachedNetworkImage(
                    imageUrl: url,
                    httpHeaders: posterImageHeaders(url),
                    memCacheWidth: _pixels,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.high,
                    fadeInDuration: const Duration(milliseconds: 300),
                    placeholder: (_, _) => const SizedBox.shrink(),
                    errorWidget: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}
