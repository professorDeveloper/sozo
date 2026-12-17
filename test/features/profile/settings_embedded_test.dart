import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/profile/presentation/widgets/settings_tiles.dart';

// The desktop Profile shell draws its panels inside a SingleChildScrollView
// that already supplies the title and the padding. A page scaffold put there
// would show a second title bar under the first, and its ListView would ask an
// unbounded parent for a height and throw. `embedded` is what lets the one
// SettingsPage serve both — which is how the 18+ switch finally reached PC.
void main() {
  Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('a page scaffold still has its own bar when it is a page', (t) async {
    await t.pumpWidget(host(
      const SettingsPageScaffold(title: 'Settings', children: [Text('row')]),
    ));
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('row'), findsOneWidget);
  });

  testWidgets('embedded brings no second bar and no title of its own', (t) async {
    await t.pumpWidget(host(
      const SettingsPageScaffold(
        title: 'Settings',
        embedded: true,
        children: [Text('row')],
      ),
    ));
    expect(find.byType(AppBar), findsNothing);
    expect(find.text('Settings'), findsNothing,
        reason: 'the panel around it supplies the title');
    expect(find.text('row'), findsOneWidget);
  });

  testWidgets('embedded survives an unbounded height, which a ListView would not',
      (tester) async {
    // This is the failure mode the flag exists for: a panel inside a
    // SingleChildScrollView gives its child infinite height.
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(
            children: const [
              SettingsPageScaffold(
                title: 'Settings',
                embedded: true,
                children: [SizedBox(height: 40, child: Text('row'))],
              ),
            ],
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull,
        reason: 'a ListView here would throw on an unbounded height');
    expect(find.text('row'), findsOneWidget);
  });
}
