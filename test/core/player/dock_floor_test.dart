import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/player/dock_floor.dart';

void main() {
  testWidgets('a message rises above the floating bar', (tester) async {
    final height = ValueNotifier<double>(0);
    addTearDown(height.dispose);
    double? pagePadding;
    late BuildContext page;

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 600),
            padding: EdgeInsets.only(bottom: 34),
          ),
          child: Builder(
            builder: (outer) => Scaffold(
              extendBody: true,
              bottomNavigationBar: DockRoom(height: height),
              body: MediaQuery(
                data: MediaQuery.of(outer),
                child: Stack(
                  children: [
                    Builder(
                      builder: (context) {
                        page = context;
                        pagePadding = MediaQuery.paddingOf(context).bottom;
                        return const SizedBox.expand();
                      },
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: DockFloor(
                        height: height,
                        child: const SizedBox(key: Key('dock'), height: 95),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(height.value, 95);

    ScaffoldMessenger.of(page).showSnackBar(
      const SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Saved'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getRect(find.text('Saved')).bottom,
      lessThan(tester.getRect(find.byKey(const Key('dock'))).top),
    );
    expect(pagePadding, 34, reason: 'the pages keep their own room');
  });
}
