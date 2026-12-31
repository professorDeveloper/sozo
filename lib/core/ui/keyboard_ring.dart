import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Whether the person moves with the keyboard right now. A focus ring is for
/// them alone: Flutter keeps the focus where the keyboard left it, and a ring
/// that stays while the mouse is used points at nothing.
class KeyboardRing {
  KeyboardRing._();

  static final ValueNotifier<bool> _shown = ValueNotifier(false);
  static bool _watching = false;

  static ValueNotifier<bool> get shown {
    _watch();
    return _shown;
  }

  static final Set<LogicalKeyboardKey> _moves = {
    LogicalKeyboardKey.tab,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
  };

  static void _watch() {
    if (_watching) return;
    _watching = true;
    HardwareKeyboard.instance.addHandler((event) {
      if (event is KeyDownEvent && _moves.contains(event.logicalKey)) {
        _shown.value = true;
      }
      return false;
    });
    GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
      if (event is PointerDownEvent) _shown.value = false;
    });
  }

  @visibleForTesting
  static void debugReset() {
    _watching = false;
    _shown.value = false;
  }
}

/// Tracks the focus of one control, and tells [builder] whether to draw it.
/// Enter and Space press the control.
class KeyboardFocusable extends StatefulWidget {
  const KeyboardFocusable({
    super.key,
    required this.onPressed,
    required this.builder,
    this.focusNode,
    this.autofocus = false,
  });

  /// Null takes the control out of the Tab order.
  final VoidCallback? onPressed;
  final Widget Function(BuildContext context, bool ring) builder;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  State<KeyboardFocusable> createState() => _KeyboardFocusableState();
}

class _KeyboardFocusableState extends State<KeyboardFocusable> {
  bool _focused = false;

  void _ringChanged() => setState(() {});

  void _focusChanged(bool focused) {
    if (focused == _focused || !mounted) return;
    focused
        ? KeyboardRing.shown.addListener(_ringChanged)
        : KeyboardRing.shown.removeListener(_ringChanged);
    setState(() => _focused = focused);
  }

  @override
  void dispose() {
    if (_focused) KeyboardRing.shown.removeListener(_ringChanged);
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final press = widget.onPressed;
    final key = event.logicalKey;
    if (press == null ||
        !(key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter ||
            key == LogicalKeyboardKey.space)) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) press();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: widget.focusNode,
    autofocus: widget.autofocus,
    canRequestFocus: widget.onPressed != null,
    skipTraversal: widget.onPressed == null,
    onKeyEvent: _onKey,
    onFocusChange: _focusChanged,
    child: widget.builder(context, _focused && KeyboardRing.shown.value),
  );
}
