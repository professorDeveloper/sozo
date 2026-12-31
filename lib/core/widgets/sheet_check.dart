import 'package:flutter/material.dart';
import 'package:soplay/core/theme/app_colors.dart';

/// A row of a sheet that is either ticked or not.
class SheetCheck extends StatelessWidget {
  const SheetCheck({
    super.key,
    required this.label,
    required this.icon,
    required this.checked,
    required this.onTap,
    this.hint,
  });

  final String label;
  final IconData icon;
  final bool checked;
  final VoidCallback? onTap;

  /// Why the row cannot be ticked, say.
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        checked: checked,
        child: ListTile(
          leading: Icon(icon, color: checked ? AppColors.primary : null),
          title: Text(label),
          subtitle: hint == null
              ? null
              : Text(
                  hint!,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
          trailing: Icon(
            checked ? Icons.check_circle_rounded : Icons.circle_outlined,
            color: checked ? AppColors.primary : AppColors.textSecondary,
          ),
          onTap: onTap,
        ),
      ),
    );
  }
}
