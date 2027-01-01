import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/presentation/widgets/home_history_section.dart';
import 'package:soplay/features/home/presentation/widgets/home_shared_widgets.dart';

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
        find.bySemanticsLabel(
          RegExp(r'^player\.resume\. Title 1\. recap\.code_season_episode'),
        ),
      ),
      isSemantics(isButton: true, hasTapAction: true, hasLongPressAction: true),
    );
    semantics.dispose();
  });

  testWidgets('a chapter is something to read', (tester) async {
    await _show(tester, [
      const HistoryItem(
        contentUrl: 'm',
        provider: 'mn:x',
        title: 'Manga',
        isSerial: true,
        episodeNumber: 34,
        episodeLabel: 'Chapter 34',
        positionMs: 5,
        durationMs: 20,
        watchedAt: 1,
        mediaType: 'manga',
      ),
    ]);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byIcon(Icons.menu_book_rounded), findsWidgets);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    expect(find.textContaining('social.chapter_one'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a film filed as one episode is a film', (tester) async {
    HistoryItem film(int n) => HistoryItem(
      contentUrl: 'f$n',
      provider: 'p',
      title: 'Film $n',
      isSerial: true,
      episodeNumber: 1,
      episodeLabel: 'Play',
      positionMs: 600000,
      durationMs: 2400000,
      watchedAt: 100 - n,
    );
    await _show(tester, [film(1), film(2)]);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Play'), findsNothing);
    expect(find.textContaining('episode'), findsNothing);
    expect(find.text('home.minutes_left'), findsNWidgets(2));
  });

  testWidgets('a small card shows the poster whole', (tester) async {
    await _show(tester, [_item(1), _item(2)]);
    await tester.pump(const Duration(seconds: 1));
    final cover = tester.getSize(find.byType(HomeNetworkImage).last);
    expect(cover.width / cover.height, closeTo(2 / 3, 0.03));
  });

  testWidgets('the small cards stand on one line', (tester) async {
    await _show(tester, [
      _item(1),
      _item(2),
      const HistoryItem(
        contentUrl: 'film',
        provider: 'p',
        title: 'Title 3',
        positionMs: 600000,
        durationMs: 2400000,
        watchedAt: 50,
      ),
      _item(4, position: 0),
    ]);
    await tester.pump(const Duration(seconds: 1));
    final covers = find.byType(HomeNetworkImage);
    final tops = {
      for (var i = 1; i < covers.evaluate().length; i++)
        tester.getRect(covers.at(i)).top,
    };
    final titles = {
      for (final n in [2, 3]) tester.getRect(find.text('Title $n')).top,
    };
    expect(tops, hasLength(1));
    expect(titles, hasLength(1));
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
      final badge = tester.getRect(find.text('recap.code_season_episode').last);
      final title = tester.getRect(find.text('Title 2'));
      expect(
        direction == TextDirection.ltr
            ? badge.left < title.left + 30
            : badge.right > title.right - 30,
        isTrue,
      );
    });
  }
}
