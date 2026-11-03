part of 'glass_surface.dart';

/// The screen edge a [GlassEdge] is fixed to: the side it is flush with,
/// and so the opposite of the one it parts from the page at.
enum GlassEdgeSide {
  /// A bar under the status bar; the page scrolls under its foot.
  top,

  /// A bar along the home indicator; the page scrolls under its top.
  bottom,
}

/// Glass that runs to the screen's edges: a top bar a page scrolls under,
/// a footer over a list, a header that appears as its page is scrolled.
///
/// [GlassShape] draws a floating thing — a rim the whole way round and
/// corners of its own. A bar fixed to an edge is not floating: three of its
/// sides are the screen's, and only the one it parts from the page at is an
/// edge at all. Given a shape, every bar in the app grew a rim across the
/// status bar and down both margins, which no system bar has; so each
/// screen hand-rolled a `BackdropFilter` instead and the app ended up with
/// a different glass per screen — nine sigmas, nine tints, and none of them
/// answering Reduce Transparency or the phone's own budget.
///
/// This is that bar, made of the one glass. [GlassGroup] decides the way it
/// is drawn once — refraction, blur or an opaque fill — and the recipe
/// gives the tint, the frost, the colour lift and the sheen, exactly as for
/// a capsule. Only the geometry is a bar's:
///
/// * the refraction's shape is pushed off the three screen sides by more
///   than its own dome ([_bleed]), so the one bend and the one lit rim are
///   at the parting edge, where the page really does go under the glass;
/// * the blur is clipped to the bar's rectangle — no corners to round;
/// * the parting edge is lit as [_Rim] lights that edge of a floating
///   shape: the foot of a top bar takes [GlassRecipe.rimShade], the top of
///   a bottom bar [GlassRecipe.rimLit], because the light falls from above
///   on a bar as on everything else. Increase Contrast replaces both with
///   the recipe's crisp edge.
///
/// [visibility] is how much of the bar is there, and is what a bar that
/// appears as the page scrolls under it moves. At zero there is no glass in
/// the tree at all: a `BackdropFilter` at sigma 0 still costs a save layer
/// on every frame, and an unscrolled page is the frame that can least
/// afford one — it is decoding the posters.
///
/// What stands on the bar is [child], drawn over the glass and never
/// faded by it: a bar's title is not glass, and fading it is the owner's
/// to do.
class GlassEdge extends StatelessWidget {
  const GlassEdge({
    super.key,
    this.side = GlassEdgeSide.top,
    this.kind = GlassKind.regular,
    this.recipe,
    this.visibility = 1,
    this.child,
  });

  /// Which screen edge the bar is flush with.
  final GlassEdgeSide side;

  final GlassKind kind;

  /// A glass of its own in place of [kind]'s ([GlassGroup.recipe]).
  final GlassRecipe? recipe;

  /// How much of the bar's glass is there, 0 to 1 ([GlassGroup.visibility]).
  final double visibility;

  /// Drawn over the glass; the bar takes its size when it is given one.
  final Widget? child;

  /// Below this the bar is nothing: no group, no read of the screen, no
  /// save layer. A tint this thin is under a 255th of a step of colour.
  static const double _gone = 1 / 255;

  @override
  Widget build(BuildContext context) {
    final shown = visibility.clamp(0.0, 1.0);
    if (shown < _gone) return child ?? const SizedBox.shrink();
    return GlassGroup(
      kind: kind,
      recipe: recipe,
      visibility: shown,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(child: _GlassEdgeShape(side)),
          ?child,
        ],
      ),
    );
  }
}

/// The bar's glass itself, drawn the way its group decided.
class _GlassEdgeShape extends StatelessWidget {
  const _GlassEdgeShape(this.side);

  final GlassEdgeSide side;

  /// How far the refraction's shape is pushed off each screen side: past
  /// its own dome ([GlassRecipe.thickness], measured in from the edge) with
  /// room over for the rim drawn on it, so nothing of those three edges
  /// reaches back into the bar.
  static double _bleed(GlassRecipe recipe) => recipe.thickness * 2 + 16;

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_GlassScope>();
    assert(scope != null, 'A GlassEdge draws inside its own GlassGroup.');
    final mode = scope?.mode ?? GlassMode.blur;
    final recipe = scope?.recipe ?? GlassRecipe.of(GlassKind.regular);
    final shown = scope?.shown ?? 1.0;
    final grounded = scope?.grounded ?? false;
    final contrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    Color fade(Color c) => shown >= 1 ? c : c.withValues(alpha: c.a * shown);

    final Widget glass = switch (mode) {
      // On a modal's own opaque material the glass reads nothing of the
      // screen: its tint over what it stands on is all there would be.
      GlassMode.liquid || GlassMode.blur when grounded => _Tint(
        fade(mode == GlassMode.liquid ? recipe.tint : recipe.blurTint),
        recipe,
        shown,
      ),
      GlassMode.liquid => _bled(
        recipe,
        LiquidGlass.grouped(
          shape: LiquidRoundedSuperellipse(borderRadius: _bleed(recipe)),
          // As on a shape: the tint is laid over the bent page and the
          // frost alike, not multiplied into the glass by the shader.
          glassContainsChild: false,
          child: _Tint(fade(recipe.tint), recipe, shown),
        ),
      ),
      GlassMode.blur when recipe.clear => _Tint(
        fade(recipe.blurTint),
        recipe,
        shown,
      ),
      GlassMode.blur => BackdropFilter(
        filter: GlassBlurFilter.of(recipe, shown),
        // Put down by switching the blur off, never by taking it out of
        // the tree: the bar keeps its shape across a push.
        enabled: !scope!.down,
        backdropGroupKey: BackdropGroup.of(context)?.backdropKey,
        child: _Tint(fade(recipe.blurTint), recipe, shown),
      ),
      GlassMode.opaque => ColoredBox(color: fade(recipe.opaque)),
    };

    return ClipRect(
      child: CustomPaint(
        foregroundPainter: _EdgeRim(
          side,
          recipe,
          // The opaque bar Reduce Transparency asks for is flat, and shows
          // the separator alone — as the system's own opaque bar does.
          lit: mode != GlassMode.opaque,
          contrast: contrast,
          shown: shown,
        ),
        child: glass,
      ),
    );
  }

  /// The refracting shape, pushed off the three screen sides so only the
  /// parting edge of it is inside the bar. The clip above cuts the rest.
  Widget _bled(GlassRecipe recipe, Widget glass) {
    final out = _bleed(recipe);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -out,
          right: -out,
          top: side == GlassEdgeSide.top ? -out : 0,
          bottom: side == GlassEdgeSide.top ? 0 : -out,
          child: glass,
        ),
      ],
    );
  }
}

/// The one lit edge of a bar: the side it parts from the page at.
///
/// [_Rim] runs its light down the height of a floating shape — full along
/// the top, gone a third of the way down, back at the foot. A bar has one
/// edge to light, so it takes the colour that edge would have had there:
/// the foot's [GlassRecipe.rimShade] under a top bar, the top's
/// [GlassRecipe.rimLit] over a bottom one. Two strokes as on a shape, the
/// outer half point at full strength and a point inside it at 0.4, so the
/// light fades into the glass instead of ending in a line.
class _EdgeRim extends CustomPainter {
  const _EdgeRim(
    this.side,
    this.recipe, {
    required this.lit,
    required this.contrast,
    required this.shown,
  });

  final GlassEdgeSide side;
  final GlassRecipe recipe;
  final bool lit;
  final bool contrast;
  final double shown;

  @override
  void paint(Canvas canvas, Size size) {
    if (shown <= 0 || size.isEmpty) return;
    final parting = side == GlassEdgeSide.top ? size.height : 0.0;
    final towards = side == GlassEdgeSide.top ? -1.0 : 1.0;

    void line(double inset, double width, Color color) {
      final y = parting + towards * inset;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()
          ..strokeWidth = width
          ..color = color.withValues(alpha: color.a * shown),
      );
    }

    if (contrast) {
      line(0.5, 1, recipe.contrastEdge);
      return;
    }
    if (recipe.hairline.a > 0) line(0.25, 0.5, recipe.hairline);
    if (!lit) return;
    final light = side == GlassEdgeSide.top ? recipe.rimShade : recipe.rimLit;
    line(0.25, 0.5, light);
    line(1, 1, light.withValues(alpha: light.a * 0.4));
  }

  @override
  bool shouldRepaint(_EdgeRim old) =>
      old.side != side ||
      old.recipe != recipe ||
      old.lit != lit ||
      old.contrast != contrast ||
      old.shown != shown;
}
