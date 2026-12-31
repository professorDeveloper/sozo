import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:soplay/core/tv/tv.dart';
import 'package:soplay/core/widgets/edge_fade.dart';

/// Words that may be longer than their place. A remote scrolls them with its
/// arrows, and leaves at either end.
class NotesScroller extends StatefulWidget {
  const NotesScroller({super.key, required this.child});

  final Widget child;

  @override
  State<NotesScroller> createState() => _NotesScrollerState();
}

class _NotesScrollerState extends State<NotesScroller> {
  static const double _step = 140;

  final _scroll = ScrollController();
  bool _long = false;
  bool _focused = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final by = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => _step,
      LogicalKeyboardKey.arrowUp => -_step,
      _ => 0.0,
    };
    final at = _scroll.position;
    final to = (at.pixels + by).clamp(at.minScrollExtent, at.maxScrollExtent);
    if (to == at.pixels) return KeyEventResult.ignored;
    _scroll.animateTo(
      to,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final words = RawScrollbar(
      controller: _scroll,
      thumbVisibility: _long,
      thumbColor: Colors.white.withValues(alpha: _focused ? 0.9 : 0.3),
      thickness: 4,
      radius: const Radius.circular(2),
      mainAxisMargin: 20,
      crossAxisMargin: 6,
      child: EdgeFade(
        child: SingleChildScrollView(controller: _scroll, child: widget.child),
      ),
    );
    if (!isTvPlatform) return words;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (scrolled) {
        final long = scrolled.metrics.maxScrollExtent > 0;
        if (long != _long) setState(() => _long = long);
        return false;
      },
      child: Focus(
        canRequestFocus: _long,
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: _onKey,
        child: words,
      ),
    );
  }
}
