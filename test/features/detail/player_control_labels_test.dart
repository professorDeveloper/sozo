import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every player control has a label in the translations', () {
    final en = jsonDecode(
      File('assets/translations/en.json').readAsStringSync(),
    );
    final source = File(
      'lib/features/detail/domain/player_controls_layout.dart',
    ).readAsStringSync();
    final keys = RegExp(
      r"labelKey: '([^']+)'",
    ).allMatches(source).map((m) => m[1]!).toList();
    expect(keys, isNotEmpty);
    for (final key in keys) {
      Object? value = en;
      for (final part in key.split('.')) {
        value = value is Map ? value[part] : null;
      }
      expect(value, isA<String>(), reason: key);
    }
  });
}
