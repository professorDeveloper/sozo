import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/manga/presentation/widgets/page_curl.dart';

void main() {
  testWidgets('without animations a swipe turns one page and stays in the '
      'chapter', (t) async {
    final events = <String>[];
    var page = 1;
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: StatefulBuilder(
            builder: (context, setState) => PageCurlView(
              pageCount: 3,
              page: page,
              paper: Colors.white,
              pageBuilder: (_, i) => Text('page $i'),
              onPageChanged: (i) {
                events.add('page $i');
                setState(() => page = i);
              },
              onPastEnd: () => events.add('next chapter'),
              onPastStart: () => events.add('previous chapter'),
            ),
          ),
        ),
      ),
    );

    Future<void> swipe(double dx) async {
      final gesture = await t.startGesture(const Offset(400, 300));
      for (var i = 0; i < 20; i++) {
        await gesture.moveBy(Offset(dx / 20, 0));
        await t.pump(const Duration(milliseconds: 8));
      }
      await gesture.up();
      await t.pumpAndSettle();
    }

    await swipe(-300);
    expect(events, ['page 2']);
    await swipe(300);
    expect(events, ['page 2', 'page 1']);
    await swipe(-300);
    await swipe(-300);
    expect(events.last, 'next chapter');
    expect(events.where((e) => e.contains('chapter')), hasLength(1));
  });
}
