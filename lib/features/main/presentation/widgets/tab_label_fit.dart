import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The one size every name on a tab bar is drawn at: the names' own size,
/// or — when one of them is wider than its tab's [room] — that size shrunk
/// by the one factor the widest name needs, for all of them alike.
///
/// Each name fitted to its own tab came out as several sizes of word on a
/// five-tab bar on a narrow phone: "Home" whole beside a "Downloads" shrunk
/// to fit. Answers the factor, 1 when every name fits; a name is then drawn
/// with [fittedScaler].
///
/// [style] is the widest the names are ever drawn, so the factor does not
/// change as the choice moves along the bar.
double tabLabelFit({
  required Iterable<String> labels,
  required TextStyle style,
  required double room,
  TextScaler scaler = TextScaler.noScaling,
  TextDirection direction = TextDirection.ltr,
}) {
  // Half a point to spare: a name landing a hair over its room would still
  // be shrunk on its own.
  final fits = math.max(0.0, room - 0.5);
  final size = style.fontSize ?? 14;
  double widthAt(String label, double fit) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textScaler: fittedScaler(scaler, size, fit),
      textDirection: direction,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  var fit = 1.0;
  for (final label in labels) {
    final whole = widthAt(label, 1);
    if (whole <= fits) continue;
    // A name's width is its glyphs, which grow with the size, and its
    // tracking, which does not: read at two sizes, the size it fits at.
    final half = widthAt(label, 0.5);
    final glyphs = 2 * (whole - half);
    final tracking = whole - glyphs;
    final own = glyphs <= 0 ? fits / whole : (fits - tracking) / glyphs;
    fit = math.min(fit, own.clamp(0.0, 1.0));
  }
  return fit;
}

/// [scaler] shrunk by [fit] for text of [size]: a linear scaler to the exact
/// size the reader's own scaling and the fit make together.
TextScaler fittedScaler(TextScaler scaler, double size, double fit) =>
    fit >= 1 ? scaler : TextScaler.linear(scaler.scale(size) * fit / size);
