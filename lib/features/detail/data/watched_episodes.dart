import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/history_episode.dart';
import 'package:soplay/features/detail/domain/playback/next_up.dart';
import 'package:soplay/features/detail/domain/playback/watch_progress.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/manga/data/chapter_read_store.dart';

/// The series an episode list is showing, as marking needs it.
class EpisodeRun {
  const EpisodeRun({
    required this.provider,
    required this.contentUrl,
    required this.title,
    required this.episodes,
    this.thumbnail,
    this.firstNumber,
    this.lastNumber,
  });

  final String provider;
  final String contentUrl;
  final String title;
  final String? thumbnail;
  final List<EpisodeEntity> episodes;

  /// Where the run starts, when [episodes] does not reach back that far.
  final int? firstNumber;

  /// The run's last number when [episodes] is only part of it.
  final int? lastNumber;

  /// [number] and everything before it, pages nobody opened included.
  ///
  /// Specials are numbered after every season without coming after them, so
  /// they are only swept up from another special.
  Set<int> upTo(int number) {
    final at = episodes.where((e) => e.episode == number).firstOrNull;
    final special = at?.season == 0;
    final first = firstNumber;
    return {
      if (first != null && !special)
        for (var n = first < 1 ? 1 : first; n <= number; n++) n,
      for (final e in episodes)
        if (e.episode <= number && (e.season == 0) == special) e.episode,
    };
  }
}

/// What marking changed, so it can be taken back.
class WatchedChange {
  const WatchedChange._(this.run, this.added, this._rowsBefore);

  final EpisodeRun run;

  /// The episodes that were not watched before.
  final List<int> added;

  /// History rows that were touched, as they were; null for one that is new.
  final Map<String, HistoryItem?> _rowsBefore;
}

typedef WatchedReport =
    Future<void> Function(EpisodeRun run, List<int> episodes);

/// Episodes of a series the viewer has watched: the ones played past the
/// watched mark, and the ones they ticked themselves.
///
/// A tick is not a history row. History is what was played, it feeds the
/// achievements and the friends' feed, and the account keeps a hundred rows of
/// it — a season ticked in one go would push everything else out. So ticks
/// live with the chapter read marks, and the only row marking writes is the
/// one the player also writes when an episode ends: the next one up.
class WatchedEpisodes {
  WatchedEpisodes({
    required HistoryService history,
    required WatchedReport report,
    ChapterReadStore? marks,
    this.settle = const Duration(seconds: 6),
  }) : _history = history,
       _send = report,
       _marks = marks ?? ChapterReadStore();

  final HistoryService _history;
  final WatchedReport _send;
  final ChapterReadStore _marks;

  /// How long trackers wait: ticks made one after another go out as one
  /// report, and Undo can still stop it — a tracker never moves back.
  final Duration settle;

  final Map<String, (EpisodeRun, Set<int>)> _pending = {};
  Timer? _timer;
  AppLifecycleListener? _lifecycle;

  static bool isFinished(HistoryItem row) => WatchProgress.isWatched(
    Duration(milliseconds: row.positionMs),
    Duration(milliseconds: row.durationMs),
  );

  /// The watched episode numbers of a title, as [among] numbers them.
  Set<int> of(
    String provider,
    String contentUrl, {
    List<EpisodeEntity> among = const [],
  }) {
    final places = HistoryEpisodes(among);
    return {
      ..._marks.read(provider, contentUrl),
      for (final row in _history.getAll())
        if (row.contentUrl == contentUrl && isFinished(row))
          ?_numberOf(row, places),
    };
  }

  static int? _numberOf(HistoryItem row, HistoryEpisodes places) =>
      places.of(row)?.episode ?? row.episodeNumber;

  /// Marks [numbers] watched, moves Continue on when it was standing on one of
  /// them, and tells the trackers once.
  Future<WatchedChange> mark(EpisodeRun run, Iterable<int> numbers) async {
    final wanted = {
      for (final n in numbers)
        if (n > 0) n,
    };
    final before = of(run.provider, run.contentUrl, among: run.episodes);
    final added = wanted.difference(before).toList()..sort();
    if (added.isEmpty) return WatchedChange._(run, added, const {});

    await _marks.mark(run.provider, run.contentUrl, added);
    final rows = await _moveContinueOn(run, wanted);
    _queue(run, added);
    return WatchedChange._(run, added, rows);
  }

  /// Marks [numbers] not watched. One that was played to the end loses its
  /// history row too, or it would still count as watched.
  Future<void> unmark(EpisodeRun run, Iterable<int> numbers) async {
    final gone = numbers.toSet();
    _unqueue(run, gone);
    await _marks.unmark(run.provider, run.contentUrl, gone);
    final places = HistoryEpisodes(run.episodes);
    await _history.removeAll([
      for (final row in _history.getAll())
        if (row.contentUrl == run.contentUrl &&
            gone.contains(_numberOf(row, places)) &&
            isFinished(row))
          row.storageKey,
    ]);
    await _moveContinueBack(run, gone);
  }

  Future<void> undo(WatchedChange change) async {
    final run = change.run;
    _unqueue(run, change.added.toSet());
    await _marks.unmark(run.provider, run.contentUrl, change.added);
    for (final MapEntry(:key, :value) in change._rowsBefore.entries) {
      if (value != null) {
        await _history.save(value);
      } else {
        await _history.removeAll([key]);
      }
    }
  }

  Future<Map<String, HistoryItem?>> _moveContinueOn(
    EpisodeRun run,
    Set<int> marked,
  ) async {
    final current = _history.get(run.contentUrl);
    if (current != null &&
        !marked.contains(_numberOf(current, HistoryEpisodes(run.episodes)))) {
      return const {};
    }
    final next = NextUp.following(
      marked.reduce((a, b) => a > b ? a : b),
      watched: of(run.provider, run.contentUrl, among: run.episodes),
      loaded: run.episodes.map((e) => e.episode),
      last: run.lastNumber,
    );
    if (next != null) return _standOn(run, next);
    if (current == null) return const {};

    // The last episode. Played in part, it is finished now; only offered, and
    // nothing of the title ever played, there is nothing left to continue.
    if (current.durationMs > 0) {
      final end = (current.durationMs * 0.97).round();
      await _history.save(
        current.copyWith(
          positionMs: end > current.positionMs ? end : current.positionMs,
          watchedAt: _after(current),
        ),
      );
    } else if (_history
            .getAll()
            .where((row) => row.contentUrl == run.contentUrl)
            .length ==
        1) {
      await _history.removeAll([current.storageKey]);
    }
    return {current.storageKey: current};
  }

  /// An episode that was only offered as the next one gives way to an earlier
  /// one that is unwatched again.
  Future<void> _moveContinueBack(EpisodeRun run, Set<int> gone) async {
    final current = _history.get(run.contentUrl);
    if (current == null || current.durationMs > 0) return;
    final at = _numberOf(current, HistoryEpisodes(run.episodes));
    if (at == null) return;
    if (!gone.any((n) => n < at)) return;

    final watched = of(run.provider, run.contentUrl, among: run.episodes);
    final behind = [
      for (final n in watched)
        if (n < at) n,
    ];
    final next = behind.isEmpty
        ? null
        : NextUp.following(
            behind.reduce((a, b) => a > b ? a : b),
            watched: watched,
            loaded: run.episodes.map((e) => e.episode),
            last: run.lastNumber,
          );
    if (next == at) return;
    if (next != null) await _standOn(run, next);
    await _history.removeAll([current.storageKey]);
  }

  /// Makes [number] the title's latest row, keeping the place in it if it was
  /// already begun.
  Future<Map<String, HistoryItem?>> _standOn(EpisodeRun run, int number) async {
    final current = _history.get(run.contentUrl);
    final found = _history.get(run.contentUrl, episodeNumber: number);
    final was = found?.episodeNumber == number ? found : null;
    final index = run.episodes.indexWhere((e) => e.episode == number);
    final episode = index < 0 ? null : run.episodes[index];
    final row =
        was?.copyWith(watchedAt: _after(current)) ??
        HistoryItem(
          contentUrl: run.contentUrl,
          provider: run.provider,
          title: run.title,
          thumbnail: run.thumbnail,
          isSerial: true,
          episodeIndex: index < 0 ? number - 1 : index,
          episodeNumber: number,
          episodeLabel: episode?.label,
          watchedAt: _after(current),
          place: episode?.season == null ? null : episode!.numberLabel,
        );
    await _history.save(row);
    return {row.storageKey: was};
  }

  int _after(HistoryItem? row) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = row?.watchedAt ?? 0;
    return now > last ? now : last + 1;
  }

  // ─── trackers ──────────────────────────────────────────────────────────

  String _keyOf(EpisodeRun run) =>
      ChapterReadStore.keyFor(run.provider, run.contentUrl);

  void _queue(EpisodeRun run, List<int> added) {
    // Trackers file specials as titles of their own.
    final specials = {
      for (final e in run.episodes)
        if (e.season == 0) e.episode,
    };
    final episodes = added.where((n) => !specials.contains(n));
    if (episodes.isEmpty) return;
    _pending[_keyOf(run)] = (
      run,
      {...?_pending[_keyOf(run)]?.$2, ...episodes},
    );
    _timer?.cancel();
    _timer = Timer(settle, () => unawaited(flush()));
    // The app may not come back from the background to a running timer.
    _lifecycle ??= AppLifecycleListener(onHide: () => unawaited(flush()));
  }

  void _unqueue(EpisodeRun run, Set<int> episodes) {
    final waiting = _pending[_keyOf(run)]?.$2;
    if (waiting == null) return;
    waiting.removeAll(episodes);
    if (waiting.isEmpty) _pending.remove(_keyOf(run));
  }

  /// Sends what is waiting now.
  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    final due = _pending.values.toList();
    _pending.clear();
    for (final (run, episodes) in due) {
      await _send(run, episodes.toList()..sort());
    }
  }
}
