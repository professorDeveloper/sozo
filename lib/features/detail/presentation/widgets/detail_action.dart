import 'package:flutter/material.dart';

import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';

/// One of the small labelled actions in the row under Play. Lives in a [Row]:
/// each takes the same width until there are too many, then they all shrink.
class DetailAction extends StatelessWidget {
  const DetailAction({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.iconWidget,
    this.onLongPress,
    this.active = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;

  /// In place of [icon], for one that draws itself.
  final Widget? iconWidget;
  final VoidCallback? onLongPress;
  final bool active;

  static const double _width = 84;
  static const double _circle = 50;

  /// Past this the names under the circles no longer fit beside each other.
  static const double _maxTextScale = 1.3;

  /// A long pair of words takes two lines instead of shrinking to nothing.
  static String _lines(String label, double scale) =>
      label.length * scale > 12 ? label.replaceFirst(' ', '\n') : label;

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.primary : AppColors.textPrimary;
    final scaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: _maxTextScale);
    return Flexible(
      child: SizedBox(
        width: _width,
        child: HoverTap(
          onTap: onTap,
          onLongPress: onLongPress,
          onSecondaryTap: onLongPress,
          borderRadius: 20,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: _circle,
                  // Plain, not glass: it scrolls with the page, and glass over
                  // moving artwork is a blur paid for on every frame.
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.12),
                        width: 0.5,
                      ),
                    ),
                    child: Center(
                      child: iconWidget ?? Icon(icon, size: 22, color: color),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                // Shrinks rather than losing its end: "Kuzatilmoqda" and
                // "Вы следите" are a little too long for a fifth of a phone.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _lines(label, scaler.scale(11.5) / 11.5),
                    maxLines: 2,
                    textScaler: scaler,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: active ? color : AppColors.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
