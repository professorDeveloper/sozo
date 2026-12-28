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

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.primary : AppColors.textPrimary;
    return Flexible(
      child: SizedBox(
        width: _width,
        child: Semantics(
          button: true,
          child: HoverTap(
            onTap: onTap,
            onLongPress: onLongPress,
            onSecondaryTap: onLongPress,
            borderRadius: 12,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  iconWidget ?? Icon(icon, size: 24, color: color),
                  const SizedBox(height: 6),
                  // Shrinks rather than losing its end: "Kuzatilmoqda" and
                  // "Вы следите" are a little too long for a fifth of a phone.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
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
      ),
    );
  }
}
