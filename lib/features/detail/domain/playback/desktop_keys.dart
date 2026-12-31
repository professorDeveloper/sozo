import 'package:flutter/services.dart';

/// The key a player shortcut is looked up by, whatever layout is switched on.
///
/// With a Russian layout the key engraved K types "л", so a shortcut asked for
/// by letter found nothing. A key that types no Latin letter is read by where
/// it sits on the keyboard instead; one that does (AZERTY, Dvorak) keeps the
/// letter printed on it. The digit row is always the digits: French layouts
/// need Shift for them.
///
/// "<" and ">" are the speed keys, the same as "[" and "]".
LogicalKeyboardKey playerKeyOf(
  LogicalKeyboardKey logical,
  PhysicalKeyboardKey physical, {
  bool shift = false,
}) {
  final digit = _digits[physical];
  if (digit != null) return digit;
  // "?" is Shift and the key beside the right Shift, and there a Russian
  // layout types a comma.
  if (shift && physical == PhysicalKeyboardKey.slash) {
    return LogicalKeyboardKey.slash;
  }
  final key =
      _unshifted[logical] ??
      (_isLatinOrNamed(logical) ? logical : _byPlace[physical] ?? logical);
  if (!shift) return key;
  if (key == LogicalKeyboardKey.comma) return LogicalKeyboardKey.bracketLeft;
  if (key == LogicalKeyboardKey.period) return LogicalKeyboardKey.bracketRight;
  return key;
}

bool _isLatinOrNamed(LogicalKeyboardKey key) {
  final id = key.keyId;
  // Printable characters live in the first plane, their code point the id.
  final printable = id & ~0xFFFFFFFF == 0;
  return !printable || id < 0x80;
}

/// Some platforms report the character Shift makes, others the key.
final _unshifted = <LogicalKeyboardKey, LogicalKeyboardKey>{
  LogicalKeyboardKey.less: LogicalKeyboardKey.bracketLeft,
  LogicalKeyboardKey.greater: LogicalKeyboardKey.bracketRight,
  LogicalKeyboardKey.question: LogicalKeyboardKey.slash,
  LogicalKeyboardKey.braceLeft: LogicalKeyboardKey.bracketLeft,
  LogicalKeyboardKey.braceRight: LogicalKeyboardKey.bracketRight,
};

final _digits = <PhysicalKeyboardKey, LogicalKeyboardKey>{
  PhysicalKeyboardKey.digit0: LogicalKeyboardKey.digit0,
  PhysicalKeyboardKey.digit1: LogicalKeyboardKey.digit1,
  PhysicalKeyboardKey.digit2: LogicalKeyboardKey.digit2,
  PhysicalKeyboardKey.digit3: LogicalKeyboardKey.digit3,
  PhysicalKeyboardKey.digit4: LogicalKeyboardKey.digit4,
  PhysicalKeyboardKey.digit5: LogicalKeyboardKey.digit5,
  PhysicalKeyboardKey.digit6: LogicalKeyboardKey.digit6,
  PhysicalKeyboardKey.digit7: LogicalKeyboardKey.digit7,
  PhysicalKeyboardKey.digit8: LogicalKeyboardKey.digit8,
  PhysicalKeyboardKey.digit9: LogicalKeyboardKey.digit9,
};

/// The keys the player uses, by their place on a US keyboard.
final _byPlace = <PhysicalKeyboardKey, LogicalKeyboardKey>{
  PhysicalKeyboardKey.keyA: LogicalKeyboardKey.keyA,
  PhysicalKeyboardKey.keyC: LogicalKeyboardKey.keyC,
  PhysicalKeyboardKey.keyF: LogicalKeyboardKey.keyF,
  PhysicalKeyboardKey.keyI: LogicalKeyboardKey.keyI,
  PhysicalKeyboardKey.keyJ: LogicalKeyboardKey.keyJ,
  PhysicalKeyboardKey.keyK: LogicalKeyboardKey.keyK,
  PhysicalKeyboardKey.keyL: LogicalKeyboardKey.keyL,
  PhysicalKeyboardKey.keyM: LogicalKeyboardKey.keyM,
  PhysicalKeyboardKey.keyN: LogicalKeyboardKey.keyN,
  PhysicalKeyboardKey.keyP: LogicalKeyboardKey.keyP,
  PhysicalKeyboardKey.keyS: LogicalKeyboardKey.keyS,
  PhysicalKeyboardKey.comma: LogicalKeyboardKey.comma,
  PhysicalKeyboardKey.period: LogicalKeyboardKey.period,
  PhysicalKeyboardKey.slash: LogicalKeyboardKey.slash,
  PhysicalKeyboardKey.bracketLeft: LogicalKeyboardKey.bracketLeft,
  PhysicalKeyboardKey.bracketRight: LogicalKeyboardKey.bracketRight,
  PhysicalKeyboardKey.minus: LogicalKeyboardKey.minus,
  PhysicalKeyboardKey.equal: LogicalKeyboardKey.equal,
  PhysicalKeyboardKey.space: LogicalKeyboardKey.space,
};
