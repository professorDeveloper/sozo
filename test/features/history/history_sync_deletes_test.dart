// A delete made while a sync is out must still reach the account: otherwise
// the row is back the next time the history is downloaded.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/data/history_sync_remote_data_source.dart';
import 'package:soplay/features/history/data/history_sync_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';

/// The account: each call waits for the test, which says what comes back.
class _Account implements HistorySyncRemoteDataSource {
  final sent = <List<HistorySyncItem>>[];
  final answers = <Completer<List<HistorySyncItem>>>[];

  @override
  Future<HistorySyncResult> sync({
    required List<HistorySyncItem> items,
    String? since,
  }) async {
    sent.add(items);
    final answer = Completer<List<HistorySyncItem>>();
    answers.add(answer);
    return HistorySyncResult(
      items: await answer.future,
      serverTime: '2027-01-01T00:00:0${sent.length}.000Z',
    );
  }

  List<String?> deletesIn(int call) => [
    for (final item in sent[call])
      if (item.isDeleted) item.key,
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

HistoryItem _film(String url, {int at = 1000}) =>
    HistoryItem(contentUrl: url, provider: 'p', title: url, watchedAt: at);

HistorySyncItem _remote(String url, {DateTime? at, bool deleted = false}) =>
    HistorySyncItem(
      provider: 'p',
      key: 'p|$url',
      contentUrl: url,
      title: url,
      watchedAt: (at ?? DateTime.utc(2026)).toIso8601String(),
      deletedAt: deleted ? DateTime.utc(2026, 6).toIso8601String() : null,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late _Account account;
  late HistoryService history;
  late HistorySyncService sync;

  setUp(() async {
    await getIt.reset();
    dir = await Directory.systemTemp.createTemp('sozo_history_sync_');
    Hive.init(dir.path);
    await Hive.openBox(AppConstants.historyBox);
    await Hive.openBox(AppConstants.settingsBox);
    account = _Account();
    history = HistoryService();
    sync = HistorySyncService(remote: account, local: history);
    getIt.registerSingleton<HistorySyncService>(sync);
  });

  tearDown(() async {
    await getIt.reset();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<void> call(int n) async {
    for (var i = 0; account.sent.length < n; i++) {
      if (i > 200) fail('the account was not asked a ${n}th time');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Set<String> left() => {for (final i in history.getAll()) i.contentUrl};

  test('a delete made during a sync goes out with the same run', () async {
    await history.save(_film('a'));
    await history.save(_film('b'));
    final run = sync.sync();
    await call(1);

    await history.remove('a');
    account.answers[0].complete([_remote('a', at: DateTime.utc(2026, 9))]);
    await call(2);
    expect(left(), {'b'}, reason: 'the answer must not put the row back');
    expect(account.deletesIn(1), ['p|a']);

    account.answers[1].complete([]);
    expect(await run, isTrue);
    expect(account.sent, hasLength(2));
  });

  test('a delete that could not be told is kept for the next sync', () async {
    await history.save(_film('a'));
    final run = sync.sync();
    await call(1);
    await history.remove('a');
    account.answers[0].complete([]);
    await call(2);
    account.answers[1].completeError(const SocketException('offline'));
    expect(await run, isTrue);

    final next = sync.sync();
    await call(3);
    expect(account.deletesIn(2), ['p|a']);
    account.answers[2].complete([]);
    await next;
  });

  test('a history cleared during a sync stays cleared', () async {
    await history.save(_film('a'));
    await history.save(_film('b'));
    final run = sync.sync();
    await call(1);
    await history.clearAll();
    account.answers[0].complete([_remote('a'), _remote('b')]);
    await call(2);
    expect(account.deletesIn(1), unorderedEquals(['p|a', 'p|b']));
    account.answers[1].complete([]);
    await run;
    expect(left(), isEmpty);
  });

  test('a delete from another device is not sent back', () async {
    await history.save(_film('a'));
    final run = sync.sync();
    await call(1);
    account.answers[0].complete([_remote('a', deleted: true)]);
    expect(await run, isTrue);
    expect(left(), isEmpty);
    expect(account.sent, hasLength(1));
  });

  test('watched elsewhere after the delete here, it is back', () async {
    await history.save(_film('a'));
    final run = sync.sync();
    await call(1);
    await history.remove('a');
    final later = DateTime.now().toUtc().add(const Duration(minutes: 1));
    account.answers[0].complete([_remote('a', at: later)]);
    await call(2);
    account.answers[1].complete([]);
    await run;
    expect(left(), {'a'});
  });
}
