import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/localization/line_height.dart';
import 'package:soplay/core/navigation/app_tab.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/ui/keyboard_ring.dart';

/// The computer's navigation: a narrow column beside the page, every
/// destination with its name under it. It never widens, so it never covers a
/// poster and the page never moves.
class DesktopSideNav extends StatelessWidget {
  const DesktopSideNav({
    super.key,
    required this.index,
    required this.items,
    required this.onSelect,
  });

  final int index;
  final List<AppTabDef> items;
  final ValueChanged<int> onSelect;

  static const double width = 88;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    decoration: BoxDecoration(
      color: AppColors.navBackground,
      border: BorderDirectional(
        end: BorderSide(color: AppColors.border, width: 0.6),
      ),
    ),
    child: ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(5, 10, 5, 10),
        children: [
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _SideNavButton(
                item: items[i],
                selected: i == index,
                onTap: () => onSelect(i),
              ),
            ),
        ],
      ),
    ),
  );
}

class _SideNavButton extends StatefulWidget {
  const _SideNavButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final AppTabDef item;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SideNavButton> createState() => _SideNavButtonState();
}

class _SideNavButtonState extends State<_SideNavButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final color = selected || _hover
        ? AppColors.textPrimary
        : AppColors.textSecondary;
    final label = widget.item.labelKey.tr();
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: KeyboardFocusable(
            onPressed: widget.onTap,
            builder: (context, ring) => AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              constraints: const BoxConstraints(minHeight: 62),
              padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.white.withValues(
                  alpha: selected ? 0.12 : (_hover ? 0.06 : 0),
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: ring ? AppColors.textPrimary : Colors.transparent,
                  width: 2,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    selected ? widget.item.activeIcon : widget.item.icon,
                    size: 23,
                    color: color,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: color,
                      fontSize: 11.5,
                      height: lineHeightFor(context, 1.15),
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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
