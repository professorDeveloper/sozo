import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Behind the loading card on a computer: the film's own picture, darkened, so
/// the window is never plain black while a stream opens. Not blurred: that is
/// a full extra pass on the graphics a weak PC has least of.
class DesktopLoadingStill extends StatelessWidget {
  const DesktopLoadingStill({super.key, required this.imageUrl, this.child});

  final String? imageUrl;

  /// What waits on top; a spinner when null.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim() ?? '';
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (url.startsWith('http'))
            RepaintBoundary(
              child: CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                alignment: const Alignment(0, -0.4),
                memCacheWidth: 1280,
                fadeInDuration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 250),
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: 1.1,
                colors: [Color(0xB3000000), Color(0x8C000000)],
              ),
            ),
          ),
          child ??
              const Center(
                child: SizedBox.square(
                  dimension: 36,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    color: Colors.white,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
