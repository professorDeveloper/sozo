import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/system/share_sheet.dart';

const _plugin = MethodChannel('dev.fluttercommunity.plus/share');

void main() {
  late List<Map<Object?, Object?>> shared;
  late bool refuses;
  String? clipboard;

  setUp(() {
    shared = [];
    refuses = false;
    clipboard = null;
    final messenger =
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_plugin, (call) async {
      if (refuses) throw PlatformException(code: 'error');
      shared.add(call.arguments as Map<Object?, Object?>);
      return 'dev.fluttercommunity.plus/share/unavailable';
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
  });

  Rect origin() => Rect.fromLTWH(
    shared.last['originX']! as double,
    shared.last['originY']! as double,
    shared.last['originWidth']! as double,
    shared.last['originHeight']! as double,
  );

  Future<void> share(
    WidgetTester tester,
    Widget Function(Widget button) place, {
    String text = 'Title\nhttps://s/x',
  }) async {
    tester.view
      ..physicalSize = const Size(780, 1688)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: place(
            Builder(
              builder: (context) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => ShareSheet.of(context).text(text),
                child: const SizedBox(width: 44, height: 44),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(GestureDetector).last);
    await tester.pumpAndSettle();
  }

  const screen = Rect.fromLTWH(0, 0, 390, 844);

  testWidgets('opens from the button that was tapped', (tester) async {
    await share(tester, (b) => Center(child: b));
    expect(shared.single['text'], 'Title\nhttps://s/x');
    expect(origin(), const Rect.fromLTWH(173, 400, 44, 44));
  });

  testWidgets('a button half off the screen still gives a place on it', (
    tester,
  ) async {
    await share(
      tester,
      (b) => Stack(children: [Positioned(left: -20, top: -20, child: b)]),
    );
    expect(origin().isEmpty, isFalse);
    expect(screen.contains(origin().topLeft), isTrue);
    expect(screen.contains(origin().bottomRight), isTrue);
  });

  testWidgets('a whole page gives its middle', (tester) async {
    await share(tester, (b) => SizedBox.expand(child: b));
    expect(origin().center, screen.center);
    expect(origin().isEmpty, isFalse);
  });

  testWidgets('refused, it copies the link and says so', (tester) async {
    refuses = true;
    await share(tester, (b) => Center(child: b));
    expect(clipboard, 'Title\nhttps://s/x');
    expect(find.text('detail.link_copied'), findsOneWidget);
  });

  testWidgets('and does not call other words a link', (tester) async {
    refuses = true;
    await share(tester, (b) => Center(child: b), text: 'I earned a medal');
    expect(find.text('watch_party.copied'), findsOneWidget);
  });
}
