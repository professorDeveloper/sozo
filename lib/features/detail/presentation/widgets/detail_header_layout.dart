/// The measures the loaded header and its placeholders have to share, or the
/// page moves as it loads.
library;

import 'package:flutter/material.dart';

import 'package:soplay/core/system/responsive.dart';

/// The main button takes the whole line on a phone and [wide] where that
/// would be a bar across the screen.
double detailButtonWidth(BuildContext context, {double wide = 360}) =>
    SozoWidth.of(context).isAtLeastMedium ? wide : double.infinity;

const double kDetailMainHeight = 50;

/// Play is wider than its stand-ins: it carries a caption and a bar.
const double kDetailPlayWidth = 460;

/// The longest line of synopsis that is still easy to read.
const double kDetailTextWidth = 900;

const TextStyle kDetailMetaStyle = TextStyle(
  fontSize: 13,
  fontWeight: FontWeight.w600,
);
