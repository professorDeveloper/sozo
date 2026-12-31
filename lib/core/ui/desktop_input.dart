import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:soplay/core/system/platform_utils.dart';

/// The hand over what can be clicked, for the [InkWell]s and buttons Flutter
/// gives it to on the web alone. Null, their own choice, off a computer.
WidgetStateMouseCursor? get clickCursor =>
    isDesktopPlatform ? WidgetStateMouseCursor.clickable : null;

/// What the person at a computer used last.
class DesktopInput {
  DesktopInput._();

  static final ValueNotifier<bool> _byKeyboard = ValueNotifier(false);
  static Offset? _rightClick;
  static bool _watching = false;

  /// Whether they move with the keyboard right now. A focus ring is for them
  /// alone: Flutter keeps the focus where the keyboard left it, and a ring
  /// that stays while the mouse is used points at nothing.
  static ValueNotifier<bool> get byKeyboard {
    watch();
    return _byKeyboard;
  }

  /// Where the right button went down, while that is the last thing done.
  static Offset? get rightClick {
    watch();
    return _rightClick;
  }

  static final Set<LogicalKeyboardKey> _moves = {
    LogicalKeyboardKey.tab,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
  };

  static bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent) {
      _rightClick = null;
      if (_moves.contains(event.logicalKey)) _byKeyboard.value = true;
    }
    return false;
  }

  static void _onPointer(PointerEvent event) {
    if (event is! PointerDownEvent) return;
    _byKeyboard.value = false;
    _rightClick =
        event.kind == PointerDeviceKind.mouse &&
            event.buttons & kSecondaryMouseButton != 0
        ? event.position
        : null;
  }

  static void watch() {
    if (_watching) return;
    _watching = true;
    HardwareKeyboard.instance.addHandler(_onKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  @visibleForTesting
  static void debugReset() {
    if (_watching) {
      HardwareKeyboard.instance.removeHandler(_onKey);
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    }
    _watching = false;
    _byKeyboard.value = false;
    _rightClick = null;
  }
}

/// Tracks the focus of one control, and tells [builder] whether to draw it.
/// Enter and Space press the control.
class KeyboardFocusable extends StatefulWidget {
  const KeyboardFocusable({
    super.key,
    required this.onPressed,
    required this.builder,
    this.onMenu,
    this.focusNode,
    this.autofocus = false,
  });

  /// Null takes the control out of the Tab order.
  final VoidCallback? onPressed;
  final Widget Function(BuildContext context, bool ring) builder;

  /// What the keyboard's own menu key opens: the same as a right click.
  final VoidCallback? onMenu;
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
        ? DesktopInput.byKeyboard.addListener(_ringChanged)
        : DesktopInput.byKeyboard.removeListener(_ringChanged);
    setState(() => _focused = focused);
  }

  @override
  void dispose() {
    if (_focused) DesktopInput.byKeyboard.removeListener(_ringChanged);
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final press = widget.onPressed;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.contextMenu && widget.onMenu != null) {
      if (event is KeyDownEvent) widget.onMenu!();
      return KeyEventResult.handled;
    }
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
    child: widget.builder(context, _focused && DesktopInput.byKeyboard.value),
  );
}
