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
    this.native = false,
    this.child,
  }) : _frosted = false,
       rim = true,
       backdrop = null;

  /// A bar whose words must read over any page: [GlassRecipe.frostedBar],
  /// always drawn as one blur. Under a frost this deep the shader's bend
  /// cannot be seen, only paid for.
  GlassEdge.frosted({
    super.key,
    this.side = GlassEdgeSide.top,
    this.visibility = 1,
    this.rim = true,
    this.backdrop,
    this.child,
  }) : kind = GlassKind.regular,
       recipe = GlassRecipe.frostedBar,
       native = false,
       _frosted = true;

  final bool _frosted;

  /// False for a pane that another one carries on from: the line belongs at
  /// the foot of the last.
  final bool rim;

  /// Shared by panes that meet, so both blur one picture of the page and no
  /// seam shows between them. It is taken where the first of them is painted.
  final BackdropKey? backdrop;

  /// Which screen edge the bar is flush with.
  final GlassEdgeSide side;

  final GlassKind kind;

  /// A glass of its own in place of [kind]'s ([GlassGroup.recipe]).
  final GlassRecipe? recipe;

  /// How much of the bar's glass is there, 0 to 1 ([GlassGroup.visibility]).
  final double visibility;

  /// Whether to let the phone draw this bar's glass itself where it can
  /// (`UIGlassEffect`, iOS 26+, hosted by [NativeGlass]) instead of the
  /// shader.
  ///
  /// The system's material is what the shader is an approximation *of*, and
  /// Apple maintains its rim, its dynamic tint and its answers to Reduce
  /// Transparency and Increase Contrast — so where a bar can afford to be a
  /// hosted UIKit view, this is the better glass. Everything else about the
  /// bar is unchanged, and on any phone that cannot host it the shader
  /// draws exactly as before.
  ///
  /// **Only for a bar that does not move.** A hosted view is not a Flutter
  /// layer: it is given a frame, and fading one means an opacity mutator
  /// pushed to the platform thread on every frame of the fade. So a bar at
  /// anything but full [visibility] stays on the shader whatever this says
  /// — which is also why a bar that appears as its page scrolls (the home
  /// bar, My List, Profile, view-all) is not a candidate and does not ask.
  /// The bars that do are the ones that are simply there: the streak
  /// page's and the cast picker's.
  final bool native;

  /// Drawn over the glass; the bar takes its size when it is given one.
  final Widget? child;

  /// Below this the bar is nothing: no group, no read of the screen, no
  /// save layer. A tint this thin is under a 255th of a step of colour.
  static const double _gone = 1 / 255;

  @override
  Widget build(BuildContext context) {
    final shown = visibility.clamp(0.0, 1.0);
    if (shown < _gone) return child ?? const SizedBox.shrink();

    Widget shape = _GlassEdgeShape(side, rim: rim);
    if (backdrop case final key?) {
      shape = BackdropGroup(backdropKey: key, child: shape);
    }
    Widget shader() => GlassGroup(
      kind: kind,
      recipe: recipe,
      visibility: shown,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(child: shape),
          ?child,
        ],
      ),
    );

    if (_frosted) {
      return GlassPickScope(pick: GlassPick.blur, child: shader());
    }
    // A fading bar is never hosted: see [native].
    if (!native || shown < 1) return shader();
    final style = kind == GlassKind.clear
        ? NativeGlassStyle.clear
        : NativeGlassStyle.regular;
    // The decision is asked for here rather than inside [NativeGlass],
    // because the two bars are not the same shape: hosted, the title is
    // stacked over a UIKit view; on the shader it is inside the
    // `GlassGroup`, where a nested glass can read the group it stands in.
    return NativeGlassDecision(
      style: style,
      builder: (context, draw) => draw == NativeGlassDraw.none
          ? shader()
          : _NativeEdge(side: side, style: style, child: child),
    );
  }
}

/// A bar whose glass is the phone's own, hosted as a UIKit view.
///
/// The geometry is [_GlassEdgeShape]'s, for the same reason: the material
/// lights the edges of its own shape, and a bar flush with the top of a
/// screen has one edge that is an edge. So the hosted view is pushed off
/// the three screen sides by more than any highlight it draws there
/// ([_bleed]) and the bar's rectangle clips the rest, leaving the system's
/// rim exactly where the page really does go under the glass.
///
/// No rim is painted over it and no tint laid on it. That is the whole
/// point of being here: the specular edge, the grey, and what both become
/// under Increase Contrast are Apple's, and they follow the OS rather than
/// our next release.
class _NativeEdge extends StatelessWidget {
  const _NativeEdge({required this.side, required this.style, this.child});

  final GlassEdgeSide side;
  final NativeGlassStyle style;
  final Widget? child;

  /// How far off each of the three screen sides the hosted view is pushed.
  /// Generous on purpose: unlike the shader's dome, the size of the
  /// material's own edge treatment is not ours to know, and it changes with
  /// the OS. 48 is past anything the system has drawn there.
  static const double _bleed = 48;

  @override
  Widget build(BuildContext context) {
    final top = side == GlassEdgeSide.top;
    return ClipRect(
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: -_bleed,
            right: -_bleed,
            top: top ? -_bleed : 0,
            bottom: top ? 0 : -_bleed,
            child: NativeGlass(
              style: style,
              // UIKit's own bar material, for a phone with no glass effect.
              material: NativeGlassMaterial.chrome,
              // Unreachable: the decision was taken above and this is the
              // branch that is not `none`. Kept honest rather than
              // asserted, since the capability can in principle change
              // between the two builds (Reduce Transparency, mid-frame).
              fallback: (context) => const SizedBox.shrink(),
            ),
          ),
          ?child,
        ],
      ),
    );
  }
}

/// The bar's glass itself, drawn the way its group decided.
class _GlassEdgeShape extends StatelessWidget {
  const _GlassEdgeShape(this.side, {this.rim = true});

  final GlassEdgeSide side;
  final bool rim;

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
      // Nothing blurs behind a held bar or on a phone that cannot spend it,
      // so a frosted one closes instead of showing the page sharp.
      GlassMode.blur
          when GlassPower.computerAt(context) ||
              identical(recipe, GlassRecipe.frostedBar) &&
                  (scope!.down || GlassPower.reducesEffectsAt(context)) =>
        ColoredBox(color: fade(recipe.opaque.withValues(alpha: 0.96))),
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
        foregroundPainter: !rim
            ? null
            : _EdgeRim(
                side,
                recipe,
                // The opaque bar Reduce Transparency asks for is flat, and
                // shows the separator alone — as the system's own opaque bar
                // does.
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
