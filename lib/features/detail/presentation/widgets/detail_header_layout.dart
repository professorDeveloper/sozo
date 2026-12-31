/// The measures the loaded header and its placeholders have to share, or the
/// page moves as it loads.
library;

import 'package:flutter/material.dart';

import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';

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

/// A ring clear of the button while a key or a remote is on it: the usual
/// tint hardly shows on white.
WidgetStateProperty<BorderSide?> _ringOnFocus([BorderSide? atRest]) =>
    WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? const BorderSide(
              color: AppColors.textPrimary,
              width: 2,
              strokeAlign: 3,
            )
          : atRest,
    );

/// The one main action of a view.
ButtonStyle detailMainButton() => ElevatedButton.styleFrom(
  backgroundColor: Colors.white,
  foregroundColor: Colors.black,
  elevation: 0,
  shape: const StadiumBorder(),
).copyWith(side: _ringOnFocus());

/// What stands beside or in place of the main action.
ButtonStyle detailQuietButton() =>
    OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      disabledForegroundColor: Colors.white.withValues(alpha: 0.6),
      backgroundColor: Colors.white.withValues(alpha: 0.1),
      shape: const StadiumBorder(),
    ).copyWith(
      side: _ringOnFocus(
        BorderSide(color: Colors.white.withValues(alpha: 0.16)),
      ),
    );
