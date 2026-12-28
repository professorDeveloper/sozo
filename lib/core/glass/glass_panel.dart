import 'package:flutter/widgets.dart';

import 'app_glass.dart';
import 'glass_surface.dart';

/// A card of words standing over a page: why a list is empty, what went
/// wrong, what to do about it.
///
/// Five screens had written this card out by hand, to the character — a
/// `ClipRRect` at 24, a `BackdropFilter` at sigma 20, a white fill at 0.06
/// inside a white border at 0.09, padded 24 by 28 — in My List's empty and
/// error views, the providers page, the trivia panel, the watch party's
/// error views, and once more in the dead copy of My List. A sixth hand
/// would have been written the same way.
///
/// It is the glass system's [GlassKind.panel]: the thick glass iOS gives
/// its popovers and its tips. So it answers Reduce Transparency with an
/// opaque card, falls back to the blur on a phone that cannot spend the
/// refraction, is held to its tint while its page is pushed, and shares
/// one read of the screen with the other glass on it — none of which the
/// five hand-written copies did.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    this.padding = const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
    this.radius = 24,
    this.expand = true,
    required this.child,
  });

  /// Inside the card, round [child].
  final EdgeInsetsGeometry padding;

  /// The card's corners.
  final double radius;

  /// Whether the card takes all the width it is offered. A card of words
  /// centred on an empty page does; one sized to its own text does not.
  final bool expand;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final inner = Padding(padding: padding, child: child);
    return GlassSurface(
      kind: GlassKind.panel,
      radius: radius,
      child: expand ? SizedBox(width: double.infinity, child: inner) : inner,
    );
  }
}
