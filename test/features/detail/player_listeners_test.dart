import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// An extension method's tear-off is a new closure every time, so
/// `removeListener(_method)` matches nothing: each player ever opened stayed
/// registered, and was called after it was gone.
void main() {
  test('no player listener is added or removed by an extension method', () {
    final parts = Directory('lib/features/detail/presentation/pages')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('player_page'));
    final source = {for (final f in parts) f.path: f.readAsStringSync()};

    final methods = <String>{
      for (final text in source.values)
        for (final ext in RegExp(
          r'^extension \w+ on _PlayerPageState \{(.*?)^\}',
          multiLine: true,
          dotAll: true,
        ).allMatches(text))
          for (final m in RegExp(
            r'^  [\w<>?]+ (\w+)\(',
            multiLine: true,
          ).allMatches(ext.group(1)!))
            m.group(1)!,
    };
    expect(methods, contains('_onMajorChange'));

    for (final MapEntry(key: path, value: text) in source.entries) {
      for (final m in RegExp(r'Listener\((\w+)\)').allMatches(text)) {
        expect(methods, isNot(contains(m.group(1))), reason: path);
      }
    }
  });
}
