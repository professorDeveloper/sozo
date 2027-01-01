// A room made and then put away with its sheet was lost: its host looked
// online to the friends who came, and had no way back but their own code.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/watch_party/data/watch_party_service.dart';
import 'package:soplay/features/watch_party/domain/entities/party_content.dart';
import 'package:soplay/features/watch_party/domain/entities/party_room.dart';
import 'package:soplay/features/watch_party/domain/entities/party_state.dart';
import 'package:soplay/features/watch_party/presentation/party_entry.dart';

class _Hive implements HiveService {
  @override
  bool get isLoggedIn => true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Service implements WatchPartyService {
  late final made = Completer<PartyRoom>();
  bool closed = false;
  @override
  final state = ValueNotifier(PartyState.empty);
  @override
  Future<PartyRoom> createParty({
    PartyContent? content,
    int? maxMembers,
    bool? onlyHostControls,
    bool? waitForAll,
  }) async {
    final room = await made.future;
    state.value = state.value.copyWith(room: room);
    return room;
  }

  @override
  Future<void> closeParty() async => closed = true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  final room = PartyRoom.fromRest(const {'code': 'AB12CD'});
  late _Service service;

  setUp(() {
    getIt.registerSingleton<HiveService>(_Hive());
    getIt.registerSingleton<WatchPartyService>(service = _Service());
  });
  tearDown(getIt.reset);

  Future<void> open(WidgetTester tester, {bool fromPlayer = false}) async {
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () =>
                        showCreatePartySheet(context, fromPlayer: fromPlayer),
                    child: const Text('together'),
                  ),
                ),
              ),
            ),
            GoRoute(
              path: '/watch-party',
              builder: (_, s) =>
                  Text('lobby ${(s.extra! as WatchPartyArgs).code}'),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('together'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> dismiss(WidgetTester tester) async {
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
  }

  testWidgets('putting the code away leads to the lobby', (tester) async {
    await open(tester);
    service.made.complete(room);
    await tester.pumpAndSettle();
    expect(find.text('AB12CD'), findsOneWidget);
    await dismiss(tester);
    expect(find.text('lobby AB12CD'), findsOneWidget);
    expect(service.closed, isFalse);
  });

  testWidgets('the button opens the lobby once', (tester) async {
    await open(tester);
    service.made.complete(room);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.groups_rounded));
    await tester.pumpAndSettle();
    expect(find.text('lobby AB12CD'), findsOneWidget);
  });

  testWidgets('in the player the film goes on', (tester) async {
    await open(tester, fromPlayer: true);
    service.made.complete(room);
    await tester.pumpAndSettle();
    await dismiss(tester);
    expect(find.text('together'), findsOneWidget);
    expect(find.textContaining('lobby'), findsNothing);
    expect(service.closed, isFalse);
  });

  testWidgets('put away before there is a code, the room is closed', (
    tester,
  ) async {
    await open(tester);
    await dismiss(tester);
    service.made.complete(room);
    await tester.pumpAndSettle();
    expect(service.closed, isTrue);
    expect(find.text('together'), findsOneWidget);
  });
}
