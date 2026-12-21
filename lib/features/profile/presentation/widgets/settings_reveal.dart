import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/tv/tv.dart';

/// Brings the row a settings search led to into view, and lights it up for a
/// moment. The search arms it with the row's title and opens the page; the
/// row that carries that title picks it up as it appears.
class SettingsReveal extends StatefulWidget {
  const SettingsReveal({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  static String? _title;
  static DateTime _at = DateTime(0);

  /// A page that never shows the row must not light it up days later.
  static const Duration _patience = Duration(seconds: 5);

  static void arm(String title) {
    _title = title;
    _at = DateTime.now();
  }

  static bool get armed =>
      _title != null && DateTime.now().difference(_at) < _patience;

  /// How far past the screen a settings list should build. A lazy list never
  /// builds a row far below the fold, and the row could not be found.
  static ScrollCacheExtent? get cacheExtent =>
      armed ? const ScrollCacheExtent.pixels(10000) : null;

  @override
  State<SettingsReveal> createState() => _SettingsRevealState();
}

class _SettingsRevealState extends State<SettingsReveal> {
  final FocusNode _focus = FocusNode(
    canRequestFocus: false,
    skipTraversal: true,
  );
  bool _found = false;

  @override
  void initState() {
    super.initState();
    if (!SettingsReveal.armed || SettingsReveal._title != widget.title) return;
    SettingsReveal._title = null;
    _found = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _show() {
    if (!mounted) return;
    if (Scrollable.maybeOf(context) != null) {
      Scrollable.ensureVisible(
        context,
        alignment: 0.3,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
    if (isTvPlatform) {
      _focus.descendants
          .where((n) => n.canRequestFocus && !n.skipTraversal)
          .firstOrNull
          ?.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_found) return widget.child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 2200),
      curve: Curves.easeInCubic,
      builder: (context, t, child) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.2 * t),
        ),
        child: child,
      ),
      child: Focus(focusNode: _focus, child: widget.child),
    );
  }
}
