import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/presentation/widgets/home_history_section.dart';

HistoryItem _item(int n, {int position = 600000}) => HistoryItem(
  contentUrl: 'u$n',
  provider: 'p',
  title: 'Title $n',
  isSerial: true,
  episodeNumber: n,
  positionMs: position,
  durationMs: position == 0 ? 0 : 2400000,
  watchedAt: 100 - n,
  place: 'S1 E$n',
);

Future<void> _show(
  WidgetTester tester,
  List<HistoryItem> items, {
  double textScale = 1,
  TextDirection direction = TextDirection.ltr,
}) async {
  tester.view
    ..physicalSize = const Size(320, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(320, 800),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Directionality(
          textDirection: direction,
          child: Scaffold(
            body: SingleChildScrollView(child: HistorySection(items: items)),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('the button on the card opens what holding it opens', (
    tester,
  ) async {
    await _show(tester, [_item(1)]);
    await tester.tap(find.byTooltip('downloads.title_actions'));
    await tester.pumpAndSettle();
    expect(find.text('home.remove_from_continue'), findsOneWidget);
  });

  testWidgets('the card is one button that says where it is', (tester) async {
    final semantics = tester.ensureSemantics();
    await _show(tester, [_item(1)]);
    expect(
      tester.getSemantics(
        find.bySemanticsLabel(RegExp(r'^player\.resume\. Title 1\. S1 E1')),
      ),
      isSemantics(isButton: true, hasTapAction: true, hasLongPressAction: true),
    );
    semantics.dispose();
  });

  for (final direction in TextDirection.values) {
    testWidgets('fits a narrow phone at large text, ${direction.name}', (
      tester,
    ) async {
      await _show(
        tester,
        [_item(1), _item(2, position: 0)],
        textScale: 1.6,
        direction: direction,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      final badge = tester.getCenter(find.text('S1 E2')).dx;
      final title = tester.getRect(find.text('Title 2'));
      expect(
        direction == TextDirection.ltr
            ? badge < title.left + 71
            : badge > title.right - 71,
        isTrue,
      );
    });
  }
}
