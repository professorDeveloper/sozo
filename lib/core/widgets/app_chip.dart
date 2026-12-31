import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/tv/tv.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/core/widgets/side_scroll.dart';

/// The app's one chip: a grey capsule, white while it is the choice made.
///
/// Selection crossfades rather than cutting: what was touched and what let go
/// are two different chips, and a hard swap leaves it unclear which moved.
class AppChip extends StatelessWidget {
  const AppChip({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.icon,
    this.count,
    this.onRemove,
    this.onMore,
  });

  final String label;

  /// Null draws the chip dim: a choice with nothing behind it.
  final VoidCallback? onTap;
  final bool selected;
  final IconData? icon;

  /// How much is behind the chip, after its label.
  final int? count;

  /// Draws a × that takes the chip away.
  final VoidCallback? onRemove;

  /// What holding the chip opens. The chosen one has a … for it too.
  final VoidCallback? onMore;

  static const double _height = 40;
  static const Duration _duration = Duration(milliseconds: 150);

  void _handleTap() {
    if (isMobilePlatform) HapticFeedback.selectionClick();
    onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final remove = onRemove;
    final more = selected && !isTvPlatform ? onMore : null;
    final chip = AnimatedContainer(
      duration: _duration,
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: selected ? Colors.white : Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(_height / 2),
      ),
      child: Material(
        color: Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: clickCursor,
          onTap: isTvPlatform || onTap == null ? null : _handleTap,
          onLongPress: isTvPlatform ? null : onMore,
          onSecondaryTap: isTvPlatform ? null : onMore,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _height),
            child: AnimatedDefaultTextStyle(
              duration: _duration,
              curve: Curves.easeOut,
              style: TextStyle(
                color: selected
                    ? Colors.black
                    : onTap == null
                    ? AppColors.textHint
                    : AppColors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(width: 16),
                  if (icon != null) ...[
                    Builder(
                      builder: (context) => Icon(
                        icon,
                        size: 16,
                        color: DefaultTextStyle.of(context).style.color,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (count case final int count)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 6),
                      child: Text(
                        '$count',
                        style: TextStyle(
                          color: selected
                              ? Colors.black54
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  if (remove != null)
                    _Remove(label: label, onTap: remove)
                  else if (more != null)
                    _More(label: label, onTap: more)
                  else
                    const SizedBox(width: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (isTvPlatform && onTap != null) {
      return TvFocusable(
        onPressed: _handleTap,
        onLongPressed: onMore,
        borderRadius: _height / 2,
        child: chip,
      );
    }
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      child: chip,
    );
  }
}

class _Remove extends StatelessWidget {
  const _Remove({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      label: '${'general.remove'.tr()} $label',
      child: InkResponse(
        mouseCursor: clickCursor,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        radius: 20,
        child: const SizedBox(
          width: 44,
          height: 44,
          child: Icon(
            Icons.close_rounded,
            size: 16,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    ),
  );
}

class _More extends StatelessWidget {
  const _More({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      label: '${MaterialLocalizations.of(context).moreButtonTooltip} $label',
      child: InkResponse(
        mouseCursor: clickCursor,
        onTap: onTap,
        radius: 20,
        child: const SizedBox(
          width: 44,
          height: AppChip._height,
          child: Icon(Icons.more_horiz_rounded, size: 18, color: Colors.black),
        ),
      ),
    ),
  );
}

/// Chips in one line that scrolls sideways.
class AppChipRow extends StatelessWidget {
  const AppChipRow({super.key, required this.chips, this.bottom = 0});

  final List<Widget> chips;
  final double bottom;

  @override
  Widget build(BuildContext context) => SideScroll.chips(
    builder: (scroll) => SingleChildScrollView(
      controller: scroll,
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
      child: Row(spacing: 8, children: chips),
    ),
  );
}
