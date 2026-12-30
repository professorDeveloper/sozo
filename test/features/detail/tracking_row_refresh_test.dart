import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/features/anilist/data/anilist_api.dart';
import 'package:soplay/features/anilist/data/anilist_service.dart';
import 'package:soplay/features/anilist/data/anilist_tracker.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/features/detail/domain/entities/record_info.dart';
import 'package:soplay/features/detail/presentation/widgets/tracking_row.dart';
import 'package:soplay/features/detail/presentation/widgets/tracking_sheet.dart';
import 'package:soplay/features/mal/data/mal_api.dart';
import 'package:soplay/features/mal/data/mal_service.dart';
import 'package:soplay/features/mal/data/mal_tracker.dart';
import 'package:soplay/features/mal/domain/entities/mal_entities.dart';

/// The account itself: [progress] is what the tracker holds.
class _AnilistAccount implements AnilistApi {
  int progress = 5;
  int reads = 0;
  final written = <int?>[];
  bool readFails = false;
  bool writeFails = false;
  Completer<void>? readGate;
  Completer<void>? writeGate;

  @override
  Future<AnilistEntryState?> entryState({
    required String token,
    required int mediaId,
  }) async {
    reads++;
    final now = AnilistEntryState(
      onList: true,
      progress: mediaId == 42 ? progress : 1,
      status: AnilistStatus.current.value,
      totalEpisodes: 12,
      entryId: 9,
      score: 8,
    );
    await readGate?.future;
    if (readFails) throw Exception('no route to host');
    return now;
  }

  @override
  Future<AnilistSaveResult> saveProgress({
    required String token,
    required int mediaId,
    int? progress,
    String? status,
    int? score,
  }) async {
    written.add(progress);
    await writeGate?.future;
    if (writeFails) throw Exception('no route to host');
    this.progress = progress ?? this.progress;
    return AnilistSaveResult(
      progress: this.progress,
      status: status ?? AnilistStatus.current.value,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Anilist implements AnilistService {
  _Anilist(this.api);
  @override
  final AnilistApi api;
  @override
  bool isConnected = true;
  @override
  String? get token => 'token';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AnilistTracker implements AnilistTracker {
  @override
  final ValueNotifier<int> revision = ValueNotifier(0);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MalAccount implements MalApi {
  int watched = 5;
  int reads = 0;
  final written = <int>[];

  @override
  Future<MalEntryState?> entryState({
    required String token,
    required int animeId,
  }) async {
    reads++;
    return MalEntryState(
      watchedEpisodes: watched,
      status: MalStatus.completed,
      totalEpisodes: 12,
      isRewatching: true,
      score: 7,
    );
  }

  @override
  Future<MalEntryState> updateProgress({
    required String token,
    required int animeId,
    required int episodes,
    String? status,
  }) async {
    written.add(episodes);
    watched = episodes;
    return MalEntryState(
      watchedEpisodes: episodes,
      status: MalStatus.completed,
      isRewatching: true,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Mal implements MalService {
  _Mal(this.api);
  @override
  final MalApi api;
  @override
  bool isConnected = false;
  @override
  String? get token => 'token';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MalTracker implements MalTracker {
  @override
  final ValueNotifier<int> revision = ValueNotifier(0);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DetailEntity _title({int anilistId = 42}) => DetailEntity(
  provider: 'fixture',
  contentId: '1',
  contentUrl: 'https://example.invalid/1',
  title: 'Fixture',
  description: '',
  thumbnail: null,
  year: null,
  duration: null,
  country: null,
  director: null,
  genres: const [],
  cast: const [],
  likes: 0,
  dislikes: 0,
  isSerial: true,
  isFavorited: null,
  screenshots: const [],
  related: const [],
  record: RecordInfo(anilistId: anilistId, malId: 7),
);

void main() {
  late _AnilistAccount account;
  late _Anilist anilist;
  late _AnilistTracker tracker;
  late _MalAccount malAccount;
  late _Mal mal;
  late _MalTracker malTracker;
  final navigator = GlobalKey<NavigatorState>();

  setUp(() {
    account = _AnilistAccount();
    anilist = _Anilist(account);
    tracker = _AnilistTracker();
    malAccount = _MalAccount();
    mal = _Mal(malAccount);
    malTracker = _MalTracker();
    getIt
      ..registerSingleton<AnilistService>(anilist)
      ..registerSingleton<AnilistTracker>(tracker)
      ..registerSingleton<MalService>(mal)
      ..registerSingleton<MalTracker>(malTracker);
  });
  tearDown(() async => getIt.reset());

  Future<void> pump(WidgetTester tester, {int anilistId = 42}) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: Scaffold(
          body: TrackingRow(detail: _title(anilistId: anilistId)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> cover(WidgetTester tester) async {
    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> uncover(WidgetTester tester) async {
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
  }

  testWidgets('back from the player, the row has the new number', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('5/12'), findsOneWidget);

    await cover(tester);
    // Three episodes in a row, reported as they are watched.
    for (var i = 0; i < 3; i++) {
      account.progress++;
      tracker.revision.value++;
      await tester.pump();
    }
    expect(account.reads, 1, reason: 'nobody is looking at the row');

    await uncover(tester);
    expect(find.text('8/12'), findsOneWidget);
    expect(account.reads, 2, reason: 'one read for all three');
  });

  testWidgets('a write that lands with the page in view is read at once', (
    tester,
  ) async {
    await pump(tester);
    account.progress = 6;
    tracker.revision.value++;
    await tester.pumpAndSettle();
    expect(find.text('6/12'), findsOneWidget);
  });

  testWidgets('a sheet over the page is not a reason to read again', (
    tester,
  ) async {
    await pump(tester);
    unawaited(
      showModalBottomSheet<void>(
        context: navigator.currentContext!,
        builder: (_) => const SizedBox(height: 100),
      ),
    );
    await tester.pumpAndSettle();
    await uncover(tester);
    expect(account.reads, 1);
  });

  testWidgets('a write of the row\'s own is not painted over', (tester) async {
    await pump(tester);
    account.writeGate = Completer();
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pump();
    expect(find.text('6/12'), findsOneWidget);

    tracker.revision.value++;
    await tester.pump();
    expect(account.reads, 1, reason: 'not while the write is out');
    expect(find.text('6/12'), findsOneWidget);

    account.writeGate!.complete();
    await tester.pumpAndSettle();
    expect(account.reads, 2, reason: 'and once it is done');
    expect(find.text('6/12'), findsOneWidget);
  });

  testWidgets('minus takes one off what the account holds', (tester) async {
    await pump(tester);
    account.progress = 6;
    await tester.tap(find.byIcon(Icons.remove_rounded));
    await tester.pumpAndSettle();
    expect(account.written, [5]);
    expect(find.text('5/12'), findsOneWidget);
  });

  testWidgets('plus never takes the account back', (tester) async {
    await pump(tester);
    account
      ..progress = 8
      ..readGate = Completer();
    tracker.revision.value++;
    await tester.pump();
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pump();
    account.readGate!.complete();
    await tester.pumpAndSettle();
    expect(account.written, isEmpty);
    expect(find.text('8/12'), findsOneWidget);
  });

  testWidgets('a write that fails puts the number back and says so', (
    tester,
  ) async {
    await pump(tester);
    account.writeFails = true;
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('5/12'), findsOneWidget);
    expect(find.text('anilist.save_failed'), findsOneWidget);
  });

  testWidgets('another title on the same page is read for itself', (
    tester,
  ) async {
    await pump(tester);
    await pump(tester, anilistId: 43);
    expect(find.text('1/12'), findsOneWidget);
  });

  testWidgets('the score is still there after a plus', (tester) async {
    await pump(tester);
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(InkWell).first);
    await tester.pumpAndSettle();
    final sheet = tester.widget<TrackingSheet>(find.byType(TrackingSheet));
    expect(sheet.entry.progress, 6);
    expect(sheet.entry.score, 8);
  });

  testWidgets('minus and plus say which is which', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    expect(find.byTooltip('detail.tracking_less'), findsOneWidget);
    expect(find.byTooltip('detail.tracking_more'), findsOneWidget);
    semantics.dispose();
  });

  group('MyAnimeList', () {
    setUp(() {
      anilist.isConnected = false;
      mal.isConnected = true;
    });

    testWidgets('back from the player, the row has the new number', (
      tester,
    ) async {
      await pump(tester);
      await cover(tester);
      malAccount.watched = 6;
      malTracker.revision.value++;
      await uncover(tester);
      expect(find.text('6/12'), findsOneWidget);
      expect(malAccount.reads, 2);
    });

    testWidgets('the score is still there after a minus', (tester) async {
      await pump(tester);
      await tester.tap(find.byIcon(Icons.remove_rounded));
      await tester.pumpAndSettle();
      expect(malAccount.written, [4]);
      await tester.tap(find.byType(InkWell).first);
      await tester.pumpAndSettle();
      final sheet = tester.widget<TrackingSheet>(find.byType(TrackingSheet));
      expect(sheet.entry.progress, 4);
      expect(sheet.entry.score, 7);
    });

    test('a write changes what it names and nothing else', () {
      const before = MalEntryState(
        watchedEpisodes: 3,
        status: MalStatus.completed,
        totalEpisodes: 12,
        isRewatching: true,
        score: 9,
      );
      final after = before.copyWith(watchedEpisodes: 4);
      expect(after.watchedEpisodes, 4);
      expect(after.isRewatching, isTrue);
      expect(after.score, 9);
      expect(after.totalEpisodes, 12);
    });
  });
}
