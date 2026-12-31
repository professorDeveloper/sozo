import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/presentation/widgets/player_top_bar_row.dart';

const _title = 'Attack on Titan: The Final Season Part Three · Episode 88';

void main() {
  Future<void> show(
    WidgetTester tester, {
    double width = 800,
    double actions = 200,
    double textScale = 1,
    bool portrait = false,
    TextDirection direction = TextDirection.ltr,
  }) => tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Directionality(
        textDirection: direction,
        child: Center(
          child: SizedBox(
            width: width,
            child: PlayerTopBarRow(
              portrait: portrait,
              leading: const [SizedBox(width: 44, height: 44)],
              title: const Text(
                _title,
                key: Key('title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15),
              ),
              actions: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: SizedBox(
                  key: const Key('actions'),
                  width: actions,
                  height: 44,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Rect at(WidgetTester tester, String key) =>
      tester.getRect(find.byKey(Key(key)));

  for (final direction in TextDirection.values) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('the title has all the actions leave, $direction, x$scale', (
        tester,
      ) async {
        await show(tester, direction: direction, textScale: scale);
        final title = at(tester, 'title');
        final actions = at(tester, 'actions');
        expect(title.width, greaterThan(500));
        expect(actions.width, 200);
        expect(title.overlaps(actions), isFalse);
        expect(
          title.center.dx < actions.center.dx,
          direction == TextDirection.ltr,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'too many actions shrink and leave the title room, $direction',
      (tester) async {
        await show(tester, width: 600, actions: 900, direction: direction);
        expect(at(tester, 'actions').width, closeTo(600 * 5 / 7, 1));
        expect(at(tester, 'title').width, greaterThan(100));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('upright, only the actions, at the far end, $direction', (
      tester,
    ) async {
      await show(tester, width: 390, portrait: true, direction: direction);
      expect(find.byKey(const Key('title')), findsNothing);
      final row = tester.getRect(find.byType(PlayerTopBarRow));
      final actions = at(tester, 'actions');
      expect(
        direction == TextDirection.ltr ? actions.right : actions.left,
        direction == TextDirection.ltr ? row.right : row.left,
      );
    });
  }
}
