import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/season/fireworks.dart';
import 'package:soplay/core/season/new_year.dart';

Finder get _show => find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is FireworksPainter,
);

final _night = DateTime(2026, 12, 31, 23, 59);

Widget _app({
  bool enabled = true,
  bool still = false,
  DateTime? now,
  VoidCallback? onTap,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Fireworks(
      enabled: enabled,
      clock: () => now ?? _night,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: const SizedBox.expand(),
      ),
    ),
  ),
);

void main() {
  setUp(() => Hive.openBox(AppConstants.settingsBox, bytes: Uint8List(0)));
  tearDown(Hive.close);

  test('the season is 20 December to 10 January', () {
    expect(NewYear.inSeason(DateTime(2026, 12, 19, 23)), isFalse);
    expect(NewYear.inSeason(DateTime(2026, 12, 20)), isTrue);
    expect(NewYear.inSeason(DateTime(2027, 1, 10, 23, 59)), isTrue);
    expect(NewYear.inSeason(DateTime(2027, 1, 11)), isFalse);
  });

  test('both sides of midnight are the same night', () {
    expect(NewYear.nightOf(_night), 2027);
    expect(NewYear.nightOf(DateTime(2027, 1, 1, 2)), 2027);
    expect(NewYear.nightOf(DateTime(2026, 12, 31, 12)), isNull);
    expect(NewYear.nightOf(DateTime(2027, 1, 1, 9)), isNull);
  });

  testWidgets('they play once, let touches through and end', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_app(onTap: () => taps++));
    expect(_show, findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.tapAt(const Offset(200, 200));
    expect(taps, 1);
    await tester.pump(const Duration(seconds: 8));
    await tester.pump();
    expect(_show, findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app());
    expect(_show, findsNothing);
  });

  testWidgets('they wait for the player to close', (tester) async {
    await tester.pumpWidget(_app(enabled: false));
    expect(_show, findsNothing);
    await tester.pumpWidget(_app());
    expect(_show, findsOneWidget);
    await tester.pumpWidget(_app(enabled: false));
    expect(_show, findsNothing);
  });

  testWidgets('only the greeting under Reduce Motion', (tester) async {
    await tester.pumpWidget(_app(still: true));
    expect(_show, findsNothing);
    expect(find.text('home.happy_new_year'), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();
    expect(find.text('home.happy_new_year'), findsNothing);
  });

  testWidgets('nothing on any other night', (tester) async {
    await tester.pumpWidget(_app(now: DateTime(2026, 12, 30, 23)));
    expect(find.text('home.happy_new_year'), findsNothing);
  });
}
