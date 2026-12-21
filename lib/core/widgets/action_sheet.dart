import 'package:flutter/material.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';

/// One row of [showActionSheet].
class SheetAction<T> {
  const SheetAction({
    required this.value,
    required this.icon,
    required this.label,
    this.hint,
    this.iconColor,
  });

  final T value;
  final IconData icon;
  final String label;
  final String? hint;
  final Color? iconColor;
}

/// The sheet a long press on a card opens: what the card is, then what can be
/// done with it. Returns the picked value, or null when it was put away.
Future<T?> showActionSheet<T>(
  BuildContext context, {
  required List<SheetAction<T>> actions,
  String? title,
  Widget? header,
}) {
  return showAdaptiveModal<T>(
    context: context,
    backgroundColor: AppColors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (sheetCtx) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.textSecondary.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            if (header != null)
              header
            else if (title != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            for (final action in actions)
              ListTile(
                leading: Icon(
                  action.icon,
                  color: action.iconColor ?? AppColors.textPrimary,
                ),
                title: Text(
                  action.label,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: action.hint == null
                    ? null
                    : Text(
                        action.hint!,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                onTap: () => Navigator.of(sheetCtx).pop(action.value),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}
