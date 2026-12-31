import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:soplay/features/detail/domain/playback/desktop_keys.dart';

/// The keyboard over the desktop player. [onKey] gets the key as the shortcut
/// list names it, whatever layout is on, and says whether it took it.
///
/// Silent while something is being typed, and with Ctrl, Alt or Cmd held:
/// those belong to the system and to text.
class DesktopPlayerKeys extends StatelessWidget {
  const DesktopPlayerKeys({
    super.key,
    required this.focusNode,
    required this.onKey,
    required this.child,
    this.autofocus = true,
  });

  final FocusNode focusNode;
  final bool autofocus;
  final bool Function(LogicalKeyboardKey key, {required bool repeat}) onKey;
  final Widget child;

  static bool _typing() {
    final field = FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    return field != null && !field.widget.readOnly;
  }

  KeyEventResult _onEvent(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final held = HardwareKeyboard.instance;
    if (held.isControlPressed || held.isAltPressed || held.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    if (_typing()) return KeyEventResult.ignored;
    final key = playerKeyOf(
      event.logicalKey,
      event.physicalKey,
      shift: held.isShiftPressed,
    );
    return onKey(key, repeat: event is KeyRepeatEvent)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: focusNode,
    autofocus: autofocus,
    onKeyEvent: _onEvent,
    child: child,
  );
}
