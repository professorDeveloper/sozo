// Marking episodes watched by hand: what counts as watched, where Continue
// goes, and what the trackers hear.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/features/detail/data/watched_episodes.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/episode_seasons.dart';
import 'package:soplay/features/detail/domain/playback/next_up.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';

const _p = 'src';
const _url = 'https://a/show';

EpisodeRun _run({int from = 1, int count = 12, int? last}) => EpisodeRun(
  provider: _p,
  contentUrl: _url,
  title: 'Show',
  episodes: [
    for (var i = 0; i < count; i++)
      EpisodeEntity(episode: from + i, label: 'E${from + i}', mediaRef: 'r'),
  ],
  lastNumber: last,
);

HistoryItem _row(int episode, {int pos = 0, int dur = 0, int at = 1000}) =>
    HistoryItem(
      contentUrl: _url,
      provider: _p,
      title: 'Show',
      isSerial: true,
      episodeIndex: episode - 1,
      episodeNumber: episode,
      positionMs: pos,
      durationMs: dur,
      watchedAt: at,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late HistoryService history;
  late WatchedEpisodes watched;
  late List<List<int>> sent;

  setUpAll(() async {
    await getIt.reset();
    dir = await Directory.systemTemp.createTemp('sozo_watched_');
    Hive.init(dir.path);
    await Hive.openBox(AppConstants.historyBox);
  });

  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  setUp(() async {
    await Hive.box(AppConstants.historyBox).clear();
    history = HistoryService();
    sent = [];
    watched = WatchedEpisodes(
      history: history,
      report: (_, episodes) async => sent.add(episodes),
      settle: const Duration(hours: 1),
    );
  });

  tearDown(() => watched.flush());

  Set<int> marks() => watched.of(_p, _url);
  int? continues() => history.get(_url)?.episodeNumber;

  group('what counts as watched', () {
    test('played past the mark, or ticked', () async {
      await history.save(_row(1, pos: 900, dur: 1000));
      await history.save(_row(2, pos: 400, dur: 1000));
      await watched.mark(_run(), [5]);
      expect(marks(), {1, 5});
    });

    test('ticking a season adds one history row, not twelve', () async {
      await watched.mark(_run(), [for (var i = 1; i <= 8; i++) i]);
      expect(marks(), hasLength(8));
      expect(history.count, 1);
    });
  });

  group('Continue', () {
    test('moves on from an episode that was ticked', () async {
      await history.save(_row(2, pos: 400, dur: 1000));
      await watched.mark(_run(), [1, 2, 3, 4, 5]);
      expect(continues(), 6);
      final next = history.get(_url)!;
      expect(next.positionMs, 0);
      expect(next.episodeLabel, 'E6');
      expect(next.episodeIndex, 5);
    });

    test('stays put when the viewer is already further on', () async {
      await history.save(_row(8, pos: 400, dur: 1000));
      await watched.mark(_run(), [1, 2, 3]);
      expect(continues(), 8);
      expect(history.get(_url)!.positionMs, 400);
    });

    test('goes past episodes watched earlier', () async {
      await history.save(_row(4, pos: 990, dur: 1000, at: 10));
      await history.save(_row(3, pos: 100, dur: 1000, at: 20));
      await watched.mark(_run(), [1, 2, 3]);
      expect(continues(), 5);
    });

    test('keeps the place in an episode that was already begun', () async {
      await history.save(_row(4, pos: 300, dur: 1000, at: 10));
      await history.save(_row(1, pos: 100, dur: 1000, at: 20));
      await watched.mark(_run(), [1, 2, 3]);
      expect(continues(), 4);
      expect(history.get(_url)!.positionMs, 300);
    });

    test('a next episode on a page nobody opened is still found', () async {
      await watched.mark(_run(from: 1, count: 100, last: 250), [100]);
      expect(continues(), 101);
      expect(history.get(_url)!.episodeLabel, isNull);
    });

    test('the last episode, played in part, is finished', () async {
      await history.save(_row(12, pos: 400, dur: 1000));
      await watched.mark(_run(), [12]);
      expect(continues(), 12);
      expect(history.get(_url)!.progress, greaterThan(0.95));
    });

    test('a whole series ticked leaves nothing to continue', () async {
      await watched.mark(_run(), [1, 2]);
      expect(continues(), 3);
      await watched.mark(_run(), [for (var i = 3; i <= 12; i++) i]);
      expect(history.get(_url), isNull);
    });
  });

  group('taking it back', () {
    test('unmarking forgets an episode that was played through', () async {
      await history.save(_row(1, pos: 990, dur: 1000));
      await watched.unmark(_run(), [1]);
      expect(marks(), isEmpty);
      expect(history.get(_url), isNull);
    });

    test('unmarking keeps the place in one that was only ticked', () async {
      await history.save(_row(1, pos: 300, dur: 1000));
      await watched.mark(_run(), [1]);
      expect(continues(), 2);
      await watched.unmark(_run(), [1]);
      expect(marks(), isEmpty);
      expect(continues(), 1);
      expect(history.get(_url)!.positionMs, 300);
    });

    test('unmarking the latest one brings Continue back to it', () async {
      await watched.mark(_run(), [1, 2, 3, 4, 5]);
      await watched.unmark(_run(), [5]);
      expect(continues(), 5);
      expect(history.count, 1);
    });

    test('undo restores the marks and the row', () async {
      await history.save(_row(2, pos: 400, dur: 1000));
      await watched.mark(_run(), [1]);
      final change = await watched.mark(_run(), [1, 2, 3, 4]);
      expect(change.added, [2, 3, 4]);
      expect(continues(), 5);

      await watched.undo(change);

      expect(marks(), {1});
      expect(continues(), 2);
      expect(history.get(_url)!.positionMs, 400);
    });
  });

  group('trackers', () {
    test('ticks made in a row are one report', () async {
      await watched.mark(_run(), [1]);
      await watched.mark(_run(), [2]);
      await watched.mark(_run(), [3, 4]);
      expect(sent, isEmpty);
      await watched.flush();
      expect(sent, [
        [1, 2, 3, 4],
      ]);
    });

    test('what was watched already is not reported again', () async {
      await history.save(_row(1, pos: 990, dur: 1000));
      await watched.mark(_run(), [1, 2]);
      await watched.flush();
      expect(sent, [
        [2],
      ]);
    });

    test('undone or unmarked in time, they never hear of it', () async {
      final change = await watched.mark(_run(), [1, 2]);
      await watched.undo(change);
      await watched.mark(_run(), [3]);
      await watched.unmark(_run(), [3]);
      await watched.flush();
      expect(sent, isEmpty);
    });
  });

  group('this and all before', () {
    EpisodeRun run(List<(int, int?)> episodes, {int? first}) => EpisodeRun(
      provider: _p,
      contentUrl: _url,
      title: 'Show',
      firstNumber: first,
      episodes: [
        for (final (n, season) in episodes)
          EpisodeEntity(episode: n, label: '', mediaRef: '', season: season),
      ],
    );

    test('is what the list holds, when it starts at the start', () {
      final r = run([(1, null), (2, null), (4, null), (5, null)]);
      expect(r.upTo(4), {1, 2, 4});
    });

    test('reaches back over pages that were jumped past', () {
      final r = run([(301, null), (302, null), (303, null)], first: 1);
      expect(r.upTo(302), {for (var n = 1; n <= 302; n++) n});
    });

    test('leaves the specials alone, and a special the seasons', () {
      final r = run([(1, 1), (2, 1), (3, 2), (4, 0), (5, 0)]);
      expect(r.upTo(3), {1, 2, 3});
      expect(r.upTo(5), {4, 5});
    });
  });

  group('the next one up', () {
    int? next(int after, Set<int> done, List<int> loaded, [int? last]) =>
        NextUp.following(after, watched: done, loaded: loaded, last: last);

    test('skips gaps in the numbering', () {
      expect(next(3, {3}, [1, 2, 3, 5, 6]), 5);
      expect(next(3, {3}, [1, 2, 3, 5, 6], 40), 5);
    });

    test('does not mistake a later page for the next episode', () {
      expect(next(50, {50}, [301, 302], 400), 51);
    });

    test('ends with the run', () {
      expect(next(6, {6}, [5, 6]), isNull);
      expect(next(400, {400}, [301, 400], 400), isNull);
    });
  });

  group('a run with seasons', () {
    final episodes = EpisodeSeasons.number([
      for (final season in const [1, 2, 0])
        for (var n = 1; n <= 3; n++)
          EpisodeEntity(
            episode: n,
            label: 'S$season E$n',
            mediaRef: '',
            season: season,
          ),
    ]);
    final run = EpisodeRun(
      provider: _p,
      contentUrl: _url,
      title: 'Show',
      episodes: episodes,
    );

    test('a row from when both seasons said 2 counts for its own', () async {
      await history.save(
        const HistoryItem(
          contentUrl: _url,
          provider: _p,
          title: 'Show',
          isSerial: true,
          episodeNumber: 2,
          episodeLabel: 'S2 E2',
          place: 'S2 E2',
          positionMs: 990,
          durationMs: 1000,
          watchedAt: 5,
        ),
      );
      expect(watched.of(_p, _url, among: episodes), {5});
    });

    test('Continue says which season it goes on to', () async {
      await watched.mark(run, [1, 2, 3]);
      expect(continues(), 4);
      expect(history.get(_url)!.place, 'S2 E1');
    });

    test('trackers are not told of specials', () async {
      await watched.mark(run, [6, 7]);
      await watched.flush();
      expect(sent, [
        [6],
      ]);
    });
  });
}
