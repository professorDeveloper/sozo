// What somebody writes in a room can be reported with its words, and the
// person can be blocked: the App Store asks for both.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/reports/domain/entities/report_payload.dart';
import 'package:soplay/features/reports/domain/repositories/reports_repository.dart';
import 'package:soplay/features/social/data/social_service.dart';
import 'package:soplay/features/watch_party/data/watch_party_service.dart';
import 'package:soplay/features/watch_party/domain/entities/party_chat_message.dart';
import 'package:soplay/features/watch_party/domain/entities/party_room.dart';
import 'package:soplay/features/watch_party/presentation/widgets/party_chat_panel.dart';
import 'package:soplay/features/watch_party/presentation/widgets/party_member_bar.dart';

class _Service implements WatchPartyService {
  @override
  final chatLog = ValueNotifier<List<PartyChatMessage>>(const [
    PartyChatMessage(userId: 'me', username: 'me', text: 'hello', ts: 1),
    PartyChatMessage(userId: 'u2', username: 'rude', text: 'bad words', ts: 2),
  ]);
  @override
  final hidden = ValueNotifier<Set<String>>(const {});
  @override
  void hidePerson(String userId) => hidden.value = {...hidden.value, userId};
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Reports implements ReportsRepository {
  ReportPayload? sent;
  @override
  Future<Result<void>> submit(ReportPayload payload) async {
    sent = payload;
    return const Success(null);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Social implements SocialService {
  String? blocked;
  @override
  Future<void> block(String userId) async => blocked = userId;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late _Service service;
  late _Reports reports;
  late _Social social;

  setUp(() {
    service = _Service();
    getIt.registerSingleton<ReportsRepository>(reports = _Reports());
    getIt.registerSingleton<SocialService>(social = _Social());
  });
  tearDown(getIt.reset);

  Future<void> openMenu(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PartyChatPanel(service: service, myUserId: 'me'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
  }

  testWidgets('a message is reported with its words', (tester) async {
    await openMenu(tester);
    await tester.tap(find.text('comments.report'));
    await tester.pumpAndSettle();
    expect(find.text('"bad words"'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'every day');
    await tester.ensureVisible(find.text('reports.submit'));
    await tester.tap(find.text('reports.submit'));
    await tester.pumpAndSettle();
    final sent = reports.sent!;
    expect((sent.targetType, sent.targetId), (ReportTargetType.user, 'u2'));
    expect(sent.message, '"bad words"\nevery day');
  });

  testWidgets('blocking takes their messages away', (tester) async {
    await openMenu(tester);
    await tester.tap(find.text('social.action_block'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('social.action_block').last);
    await tester.pumpAndSettle();
    expect((social.blocked, service.hidden.value.single), ('u2', 'u2'));
  });

  testWidgets('a long message leaves room for a note', (tester) async {
    service.chatLog.value = [
      PartyChatMessage(userId: 'u2', username: 'r', text: 'x' * 500, ts: 1),
    ];
    await openMenu(tester);
    await tester.tap(find.text('comments.report'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'y' * 400);
    await tester.ensureVisible(find.text('reports.submit'));
    await tester.tap(find.text('reports.submit'));
    await tester.pumpAndSettle();
    expect(reports.sent!.message!.length, 500);
  });

  group('the member strip', () {
    Future<void> open(
      WidgetTester tester,
      String name, {
      bool isHost = false,
      void Function(String, PartyMemberAction)? onAction,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PartyMemberBar(
              service: service,
              myUserId: 'me',
              isHost: isHost,
              onAction: (m, a) => onAction?.call(m.userId, a),
              room: PartyRoom.fromRest(const {
                'code': 'AB12CD',
                'members': [
                  {'userId': 'me', 'username': 'me', 'online': true},
                  {'userId': 'u1', 'username': 'h', 'role': 'host'},
                  {'userId': 'u2', 'username': 'rude', 'online': true},
                ],
              }),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }

    testWidgets('a guest reports somebody who wrote nothing', (tester) async {
      await open(tester, 'rude');
      expect(find.text('watch_party.make_host'), findsNothing);
      expect(find.text('watch_party.remove_member'), findsNothing);
      await tester.tap(find.text('comments.report'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('reports.submit'));
      await tester.tap(find.text('reports.submit'));
      await tester.pumpAndSettle();
      final sent = reports.sent!;
      expect((sent.targetType, sent.targetId), (ReportTargetType.user, 'u2'));
    });

    testWidgets('a guest blocks the host', (tester) async {
      await open(tester, 'h');
      await tester.tap(find.text('social.action_block'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('social.action_block').last);
      await tester.pumpAndSettle();
      expect((social.blocked, service.hidden.value.single), ('u1', 'u1'));
      expect(find.text('h'), findsNothing, reason: 'nor is their name left');
      expect(find.text('—'), findsOneWidget);
      expect(find.text('rude'), findsOneWidget);
    });

    testWidgets('the host has both menus in one', (tester) async {
      final done = <(String, PartyMemberAction)>[];
      await open(
        tester,
        'rude',
        isHost: true,
        onAction: (id, a) => done.add((id, a)),
      );
      expect(find.text('comments.report'), findsOneWidget);
      await tester.tap(find.text('watch_party.remove_member'));
      await tester.pumpAndSettle();
      expect(done, [('u2', PartyMemberAction.remove)]);
    });

    testWidgets('nobody reports themselves', (tester) async {
      await open(tester, 'watch_party.you');
      expect(find.text('comments.report'), findsNothing);
    });
  });
}
