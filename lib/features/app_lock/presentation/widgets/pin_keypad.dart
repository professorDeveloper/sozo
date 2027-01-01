import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/ui/desktop_input.dart';

class PinKeypad extends StatefulWidget {
  const PinKeypad({
    super.key,
    required this.onDigit,
    required this.onBackspace,
    this.onBiometric,
    this.biometricIcon,
    this.keySize = maxKeySize,
  });

  static const double maxKeySize = 72;

  /// What every row adds to the height of its keys.
  static const double rowGap = 12;

  /// The touch keys' diameter; the desktop tiles keep their own size.
  final double keySize;

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback? onBiometric;
  final IconData? biometricIcon;

  @override
  State<PinKeypad> createState() => _PinKeypadState();
}

class _PinKeypadState extends State<PinKeypad> {
  static final _numpad = <LogicalKeyboardKey, String>{
    LogicalKeyboardKey.numpad0: '0',
    LogicalKeyboardKey.numpad1: '1',
    LogicalKeyboardKey.numpad2: '2',
    LogicalKeyboardKey.numpad3: '3',
    LogicalKeyboardKey.numpad4: '4',
    LogicalKeyboardKey.numpad5: '5',
    LogicalKeyboardKey.numpad6: '6',
    LogicalKeyboardKey.numpad7: '7',
    LogicalKeyboardKey.numpad8: '8',
    LogicalKeyboardKey.numpad9: '9',
  };

  // Which sensor the device actually has, once local_auth has answered. No
  // caller passes [PinKeypad.biometricIcon], so without this a Face ID iPhone
  // was offered a fingerprint glyph for a reader it does not have.
  IconData? _sensorIcon;

  @override
  void initState() {
    super.initState();
    if (isDesktopPlatform) {
      HardwareKeyboard.instance.addHandler(_onKey);
    }
    _loadSensorIcon();
  }

  @override
  void didUpdateWidget(PinKeypad oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The biometric key appears only once the lock reports it is usable, which
    // can be after the first build.
    if (oldWidget.onBiometric == null && widget.onBiometric != null) {
      _loadSensorIcon();
    }
  }

  Future<void> _loadSensorIcon() async {
    if (widget.onBiometric == null || widget.biometricIcon != null) return;
    // Phone only: the query is here for Face ID, and the desktop and TV builds
    // keep the icon they shipped with.
    if (isDesktopPlatform || isTvPlatform) return;
    try {
      final types = await LocalAuthentication().getAvailableBiometrics();
      if (!mounted || !types.contains(BiometricType.face)) return;
      setState(() => _sensorIcon = Icons.face_rounded);
    } catch (_) {
      // An unavailable plugin or a locked-out sensor leaves the default glyph.
    }
  }

  @override
  void dispose() {
    if (isDesktopPlatform) {
      HardwareKeyboard.instance.removeHandler(_onKey);
    }
    super.dispose();
  }

  // Desktop: accept physical keyboard input (digits + backspace) globally
  // while the keypad is on screen — independent of widget focus.
  bool _onKey(KeyEvent event) {
    if (!mounted) return false;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete) {
      widget.onBackspace();
      return true;
    }
    final ch = event.character;
    if (ch != null && ch.length == 1 && '0123456789'.contains(ch)) {
      widget.onDigit(ch);
      return true;
    }
    final numpad = _numpad[key];
    if (numpad != null) {
      widget.onDigit(numpad);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final rows = <List<_Key>>[
      [_Key.digit('1'), _Key.digit('2'), _Key.digit('3')],
      [_Key.digit('4'), _Key.digit('5'), _Key.digit('6')],
      [_Key.digit('7'), _Key.digit('8'), _Key.digit('9')],
      [
        widget.onBiometric != null
            ? _Key.action(
                icon:
                    widget.biometricIcon ??
                    _sensorIcon ??
                    Icons.fingerprint_rounded,
                action: _KeyAction.biometric,
                semanticLabel: 'app_lock.biometric'.tr(),
              )
            : _Key.empty(),
        _Key.digit('0'),
        _Key.action(
          icon: Icons.backspace_outlined,
          action: _KeyAction.backspace,
          semanticLabel: 'general.delete'.tr(),
        ),
      ],
    ];

    final column = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: PinKeypad.rowGap / 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final k in row)
                  _KeyButton(
                    data: k,
                    size: widget.keySize,
                    onTap: () => _handle(k),
                  ),
              ],
            ),
          ),
      ],
    );

    // Desktop: keep the tiles grouped instead of spread across a wide window.
    // (Physical keyboard input is handled globally — see initState.)
    if (isDesktopPlatform) {
      return Center(child: SizedBox(width: 288, child: column));
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: column,
    );
  }

  void _handle(_Key k) {
    HapticFeedback.selectionClick();
    switch (k.action) {
      case _KeyAction.digit:
        widget.onDigit(k.label!);
      case _KeyAction.backspace:
        widget.onBackspace();
      case _KeyAction.biometric:
        widget.onBiometric?.call();
      case _KeyAction.none:
        break;
    }
  }
}

enum _KeyAction { digit, backspace, biometric, none }

class _Key {
  _Key._({this.label, this.icon, this.semanticLabel, required this.action});
  factory _Key.digit(String d) => _Key._(label: d, action: _KeyAction.digit);
  factory _Key.action({
    required IconData icon,
    required _KeyAction action,
    String? semanticLabel,
  }) => _Key._(icon: icon, action: action, semanticLabel: semanticLabel);
  factory _Key.empty() => _Key._(action: _KeyAction.none);

  final String? label;
  final IconData? icon;

  /// What a screen reader announces for a key the viewer cannot read, on the
  /// one screen that stands between them and the whole app.
  final String? semanticLabel;
  final _KeyAction action;
}

class _KeyButton extends StatefulWidget {
  const _KeyButton({
    required this.data,
    required this.size,
    required this.onTap,
  });
  final _Key data;
  final double size;
  final VoidCallback onTap;

  @override
  State<_KeyButton> createState() => _KeyButtonState();
}

class _KeyButtonState extends State<_KeyButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    if (data.action == _KeyAction.none) {
      return SizedBox.square(dimension: widget.size);
    }

    final child = Center(
      child: data.icon != null
          ? Icon(data.icon, color: AppColors.textPrimary, size: 26)
          : Text(
              data.label!,
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.3),
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: isDesktopPlatform ? 24 : 28,
                fontWeight: isDesktopPlatform
                    ? FontWeight.w600
                    : FontWeight.w500,
              ),
            ),
    );

    // Sozo-Desktop: filled rounded-rect tiles with a hover lighten.
    if (isDesktopPlatform) {
      return _labelled(
        MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 78,
              height: 60,
              decoration: BoxDecoration(
                color: _hover ? AppColors.card : AppColors.surface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: child,
            ),
          ),
        ),
      );
    }

    return _labelled(
      SizedBox.square(
        dimension: widget.size,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            mouseCursor: clickCursor,
            onTap: widget.onTap,
            child: child,
          ),
        ),
      ),
    );
  }

  /// A digit reads itself; an icon-only key announces nothing at all without
  /// this.
  Widget _labelled(Widget button) {
    final label = widget.data.semanticLabel;
    if (label == null) return button;
    return Semantics(button: true, label: label, child: button);
  }
}
