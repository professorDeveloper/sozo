import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/system/whats_new.dart';
import 'package:soplay/core/widgets/new_mark.dart';
import 'package:soplay/features/profile/presentation/widgets/settings_tiles.dart';

const _now = ['list_folders', 'tonight', 'moments', 'stremio', 'winter_mode'];

void main() {
  Future<void> cameFrom(String version) async {
    final box = await Hive.openBox(
      AppConstants.settingsBox,
      bytes: Uint8List(0),
    );
    await box.put(AppConstants.whatsNewVersionKey, version);
  }

  tearDown(Hive.close);

  test('an update from 3.2.1 points at what came since, and no more', () async {
    await cameFrom('3.2.1');
    expect(WhatsNew.features.keys.where(WhatsNew.isNew), _now);
  });

  test('who starts with 3.3.0 is told of nothing', () async {
    await cameFrom('3.3.0');
    expect(WhatsNew.anyNew(WhatsNew.features.keys), isFalse);
  });

  test('opening one leaves the others', () async {
    await cameFrom('3.2.1');
    var told = 0;
    void hear() => told++;
    WhatsNew.revision.addListener(hear);
    addTearDown(() => WhatsNew.revision.removeListener(hear));
    await WhatsNew.markSeen('tonight');
    await WhatsNew.markSeen('tonight');
    expect(told, 1);
    expect(_now.where(WhatsNew.isNew), [
      'list_folders',
      'moments',
      'stremio',
      'winter_mode',
    ]);
  });

  test('without its box there is nothing to say', () async {
    expect(WhatsNew.isNew('tonight'), isFalse);
    await WhatsNew.markSeen('tonight');
  });

  testWidgets('a row keeps its mark for what is further in', (tester) async {
    await tester.runAsync(() => cameFrom('3.2.1'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              SettingsNavTile(
                title: 'Folders',
                featureId: 'list_folders',
                onTap: () {},
              ),
              SettingsNavTile(
                title: 'Sources',
                leadsTo: const ['stremio'],
                onTap: () {},
              ),
              const NewDot(_now),
            ],
          ),
        ),
      ),
    );
    Finder mark(String row) => find.descendant(
      of: find.widgetWithText(SettingsNavTile, row),
      matching: find.text('general.new_badge'),
    );
    expect(mark('Folders'), findsOneWidget);
    expect(mark('Sources'), findsOneWidget);

    await tester.tap(find.text('Folders'));
    await tester.tap(find.text('Sources'));
    await tester.pumpAndSettle();
    expect(mark('Folders'), findsNothing);
    expect(mark('Sources'), findsOneWidget);

    await WhatsNew.markSeen('stremio');
    await tester.pump();
    expect(mark('Sources'), findsNothing);
  });
}
