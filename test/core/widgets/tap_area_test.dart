import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/widgets/tap_area.dart';

void main() {
  testWidgets('a small control answers 44 points and is drawn as before', (
    tester,
  ) async {
    var taps = 0;
    const pill = Key('pill');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: TapArea(
              child: Material(
                key: pill,
                child: InkWell(
                  onTap: () => taps++,
                  child: const SizedBox(width: 80, height: 20),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byKey(pill)), const Size(80, 20));
    final area = tester.getRect(find.byType(TapArea));
    expect(area.size, const Size(80, 44));
    expect(tester.getCenter(find.byKey(pill)), area.center);

    await tester.tapAt(area.topCenter + const Offset(0, 1));
    await tester.tapAt(area.bottomCenter - const Offset(0, 1));
    await tester.tapAt(area.center);
    expect(taps, 3);
    await tester.tapAt(area.topCenter - const Offset(0, 4));
    expect(taps, 3);
  });
}
