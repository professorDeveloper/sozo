import 'package:flutter/material.dart';

import 'app_glass.dart';
import '../system/responsive.dart';
import 'glass_surface.dart';

/// A round glass button floating over artwork: the back arrow over an
/// actor's photo, the ✕ over a challenge's backdrop.
///
/// Two pages had written it out identically — a `ClipOval` over a
/// `BackdropFilter` at sigma 8 over a 38-point box of black at 0.38 — and
/// both carried the same two faults:
///
/// * **Nothing to announce.** A bare `GestureDetector` round an `Icon` is
///   an unlabelled tap target: VoiceOver reads the icon's name if it reads
///   anything at all. [semanticLabel] is required here, so a new one
///   cannot be added without one.
/// * **38 points of target.** Apple asks 44 by 44, and both buttons sit in
///   the top-left corner, the hardest place on a large phone to hit. The
///   glass stays the size it was ([size]); the target round it is 44.
///
/// The glass itself is the app's small-shape recipe
/// (`GlassRecipe.of(kind, compact: true)`): a heavier frost and a lighter
/// grey than a bar's, as the system's own small controls are. So it also
/// answers Reduce Transparency, falls back to the blur where the shader
/// cannot run, and is held to its tint while its page is pushed.
class GlassCircleButton extends StatelessWidget {
  const GlassCircleButton({
    super.key,
    required this.icon,
    required this.onTap,
    required this.semanticLabel,
    this.size = 38,
    this.iconSize = 18,
    this.iconColor = Colors.white,
  });

  final IconData icon;
  final VoidCallback? onTap;

  /// What a screen reader says. Required: see above.
  final String semanticLabel;

  /// Across the glass. The target round it is always at least 44.
  final double size;
  final double iconSize;
  final Color iconColor;

  /// The least a tap target may be, in points, on either axis.
  static const double target = 44;

  @override
  Widget build(BuildContext context) {
    final box = size < target ? target : size;
    final button = Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel,
      child: TapArea(
        onTap: onTap,
        radius: box / 2,
        // The whole 44 answers, not the glass alone: the corner of a large
        // phone is where a thumb is least accurate.
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: box,
          height: box,
          child: Center(
            child: SizedBox(
              width: size,
              height: size,
              child: GlassSurface(
                kind: GlassKind.regular,
                compact: true,
                child: Center(
                  child: Icon(icon, size: iconSize, color: iconColor),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return DesktopTip(message: semanticLabel, child: button);
  }
}
