import 'package:flutter/material.dart';
import 'package:soplay/features/detail/presentation/widgets/player_menus.dart';

/// One row of the player's right-click menu.
@immutable
class DesktopMenuEntry {
  const DesktopMenuEntry({
    required this.label,
    this.icon,
    this.hint,
    this.checked,
    this.value,
    this.onPick,
    this.submenu,
  });

  final String label;
  final IconData? icon;

  /// The key that does the same.
  final String? hint;
  final bool? checked;

  /// What a submenu stands on now, "1.25x".
  final String? value;
  final VoidCallback? onPick;
  final PlayerMenu? submenu;
}

/// Opens the right-click menu of the desktop player at the mouse.
///
/// Sits beside the picture, not around it: a MenuAnchor counts its child as
/// part of the menu, and a click on the picture has to close it.
class DesktopPlayerMenu extends StatefulWidget {
  const DesktopPlayerMenu({
    super.key,
    required this.entries,
    required this.onOpenChanged,
  });

  /// Asked each time it opens, never while the player rebuilds.
  final List<List<DesktopMenuEntry>> Function() entries;
  final ValueChanged<bool> onOpenChanged;

  @override
  State<DesktopPlayerMenu> createState() => DesktopPlayerMenuState();
}

class DesktopPlayerMenuState extends State<DesktopPlayerMenu> {
  final MenuController _controller = MenuController();
  List<List<DesktopMenuEntry>> _entries = const [];

  bool get isOpen => _controller.isOpen;

  void openAt(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    setState(() => _entries = widget.entries());
    final at = box.globalToLocal(global);
    // The rows built above have to be the ones it opens with.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.open(position: at);
    });
  }

  void close() => _controller.close();

  static const _style = MenuStyle(
    backgroundColor: WidgetStatePropertyAll(Color(0xFF1A1A1C)),
    surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
    shadowColor: WidgetStatePropertyAll(Colors.black),
    elevation: WidgetStatePropertyAll(8),
    padding: WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6)),
    maximumSize: WidgetStatePropertyAll(Size(360, 420)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        side: BorderSide(color: Color(0x1FFFFFFF)),
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
    ),
  );

  static final _rowStyle = ButtonStyle(
    foregroundColor: const WidgetStatePropertyAll(Colors.white),
    iconColor: const WidgetStatePropertyAll(Colors.white70),
    iconSize: const WidgetStatePropertyAll(18),
    overlayColor: WidgetStatePropertyAll(Colors.white.withValues(alpha: 0.10)),
    minimumSize: const WidgetStatePropertyAll(Size(220, 40)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
    textStyle: const WidgetStatePropertyAll(
      TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    ),
  );

  static const _hintStyle = TextStyle(
    color: Colors.white54,
    fontSize: 12,
    fontWeight: FontWeight.w600,
  );

  Widget _tick(bool on) =>
      Icon(on ? Icons.check_rounded : null, size: 18, color: Colors.white);

  Widget _label(String text) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 220),
    child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
  );

  Widget _row(DesktopMenuEntry e) {
    final icon = e.icon == null ? null : Icon(e.icon);
    final sub = e.submenu;
    if (sub != null) {
      return SubmenuButton(
        style: _rowStyle,
        menuStyle: _style,
        leadingIcon: icon,
        trailingIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (e.value case final v?)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 110),
                child: Text(
                  v,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _hintStyle,
                ),
              ),
            const Icon(Icons.chevron_right_rounded, size: 18),
          ],
        ),
        menuChildren: [
          for (final o in sub.options)
            MenuItemButton(
              style: _rowStyle,
              leadingIcon: _tick(o.checked ?? false),
              onPressed: o.onPick,
              child: _label(o.title),
            ),
        ],
        child: _label(e.label),
      );
    }
    return MenuItemButton(
      style: _rowStyle,
      leadingIcon: e.checked == null ? icon : _tick(e.checked!),
      trailingIcon: e.hint == null ? null : Text(e.hint!, style: _hintStyle),
      onPressed: e.onPick,
      child: _label(e.label),
    );
  }

  @override
  Widget build(BuildContext context) {
    final runs = _entries.where((r) => r.isNotEmpty).toList();
    return MenuAnchor(
      controller: _controller,
      style: _style,
      consumeOutsideTap: true,
      onOpen: () => widget.onOpenChanged(true),
      onClose: () => widget.onOpenChanged(false),
      menuChildren: [
        for (var i = 0; i < runs.length; i++) ...[
          if (i > 0)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Divider(height: 1, color: Color(0x1FFFFFFF)),
            ),
          for (final e in runs[i]) _row(e),
        ],
      ],
      child: const SizedBox.shrink(),
    );
  }
}
