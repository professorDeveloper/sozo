// The server's error codes ("not_found", "locked") were shown as they came, in
// a black bar over the page that already said it in words.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/watch_party/data/watch_party_service.dart';
import 'package:soplay/features/watch_party/domain/entities/party_chat_message.dart';
import 'package:soplay/features/watch_party/domain/entities/party_reaction.dart';
import 'package:soplay/features/watch_party/domain/entities/party_room.dart';
import 'package:soplay/features/watch_party/domain/entities/party_state.dart';
import 'package:soplay/features/watch_party/presentation/pages/watch_party_page.dart';

class _Hive implements HiveService {
  @override
  bool get isLoggedIn => true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Service implements WatchPartyService {
  @override
  final ValueNotifier<Set<String>> hidden = ValueNotifier(const {});
  final errorCtrl = StreamController<String>.broadcast(sync: true);
  @override
  final state = ValueNotifier(PartyState.empty);
  @override
  final chatLog = ValueNotifier<List<PartyChatMessage>>(const []);
  @override
  Stream<String> get errors => errorCtrl.stream;
  @override
  Stream<PartyReaction> get reactions => const Stream.empty();
  @override
  Future<void> joinParty(String code) async {}

  void refuse(String code) {
    state.value = state.value.copyWith(errorCode: code);
    errorCtrl.add(code);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late _Service service;

  setUp(() {
    Localization.load(
      const Locale('en'),
      translations: Translations(
        jsonDecode(File('assets/translations/en.json').readAsStringSync())
            as Map<String, dynamic>,
      ),
    );
    getIt.registerSingleton<HiveService>(_Hive());
    getIt.registerSingleton<WatchPartyService>(service = _Service());
  });
  tearDown(getIt.reset);

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: WatchPartyPage(code: 'AB12CD')),
    );
    await tester.pump();
  }

  testWidgets('a wrong code is said once, by the page', (tester) async {
    await open(tester);
    service.refuse('not_found');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Party not found or already closed'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('in the room a refusal is said in words', (tester) async {
    await open(tester);
    service.state.value = service.state.value.copyWith(
      phase: PartyPhase.inRoom,
      myUserId: 'me',
      room: PartyRoom.fromRest(const {'code': 'AB12CD'}),
    );
    await tester.pump();
    for (final (code, words) in [
      ('forbidden', 'Only the host can control playback'),
      ('rate', 'Slow down a little'),
      ('bad_target', 'Something went wrong'),
    ]) {
      service.refuse(code);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(words), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 400));
    }
    await tester.pumpWidget(const SizedBox());
  });
}
