// The search tab's header as it folds over the page of a phone.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/features/search/presentation/widgets/search_header.dart';

void main() {
  late SearchHeaderMetrics metrics;

  setUp(() => debugPhoneLayout = true);
  tearDown(() => debugPhoneLayout = false);

  Future<void> show(
    WidgetTester tester,
    double progress, {
    TextDirection direction = TextDirection.ltr,
  }) async {
    tester.view
      ..physicalSize = const Size(360, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final text = TextEditingController();
    final focus = FocusNode();
    addTearDown(text.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: direction,
          child: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: Builder(
                builder: (context) {
                  metrics = SearchHeaderMetrics.of(context, topPad: 20);
                  return SearchStickyHeader(
                    progress: progress,
                    topPad: 20,
                    controller: text,
                    focus: focus,
                    hasActiveFilter: false,
                    showFilter: true,
                    onFilterTap: () {},
                    onMultiSearchTap: () {},
                    onTorrentTap: () {},
                    onQueryChanged: (_) {},
                    onSubmitted: (_) {},
                    onClear: () {},
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Rect action(WidgetTester tester, IconData icon) => tester.getRect(
    find.ancestor(
      of: find.byIcon(icon),
      matching: find.byType(SearchRoundAction),
    ),
  );

  for (final direction in TextDirection.values) {
    testWidgets('the field moves beside the actions, which stay where they '
        'are, ${direction.name}', (tester) async {
      await show(tester, 0, direction: direction);
      final open = tester.getRect(find.byType(TextField));
      final filter = action(tester, Icons.tune_rounded);
      expect(open.top, greaterThan(filter.bottom));
      expect(filter.size.shortestSide, greaterThanOrEqualTo(44));

      for (final t in [0.25, 0.5, 0.75, 1.0]) {
        await show(tester, t, direction: direction);
        expect(tester.takeException(), isNull);
        expect(action(tester, Icons.tune_rounded).left, filter.left);
        expect(
          tester.getSize(find.byType(SearchStickyHeader)).height,
          closeTo(metrics.expanded - metrics.range * t, 0.01),
          reason: 'its foot follows the page',
        );
      }
      final folded = tester.getRect(find.byType(TextField));
      expect(folded.overlaps(action(tester, Icons.tune_rounded)), isFalse);
      expect(
        folded.overlaps(action(tester, Icons.travel_explore_rounded)),
        isFalse,
      );
      expect(folded.top, lessThan(filter.bottom));
      expect(find.byIcon(Icons.hub_rounded), findsNothing);
    });
  }
}
