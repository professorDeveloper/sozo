import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/first_episode.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/domain/continue_watching.dart';

enum MainActionKind { start, resume, next, again }

/// What is known about how far a title goes.
class KnownRun {
  const KnownRun({this.episodes = const [], this.total = 0, this.newest = 0});

  /// The part of the list that has been loaded, and how long all of it is.
  final List<EpisodeEntity> episodes;
  final int total;

  /// The highest number heard of, from a follow or a new release.
  final int newest;

  bool get _whole => episodes.isNotEmpty && episodes.length >= total;

  /// The one after [number], or null when nothing says there is one.
  EpisodeEntity? after(int number) {
    EpisodeEntity? next;
    for (final e in episodes) {
      if (e.episode <= number) continue;
      if (next == null || e.episode < next.episode) next = e;
    }
    // Part of a long run can begin far past the one that follows.
    if (next != null && (_whole || next.episode == number + 1)) {
      return next;
    }
    final goesOn =
        next != null || (!_whole && (newest > number || total > number));
    return goesOn
        ? EpisodeEntity(episode: number + 1, label: '', mediaRef: '')
        : null;
  }
}

/// What the main button of a title says and does.
class MainAction {
  const MainAction(
    this.kind, {
    this.reader = false,
    this.episode,
    this.place,
    this.progress = 0,
    this.left,
    this.at = Duration.zero,
  });

  final MainActionKind kind;

  /// Chapters rather than episodes.
  final bool reader;

  /// The number on offer. For a title started from the beginning it is known
  /// only once the list is, and null opens the list.
  final int? episode;

  /// "S2 E5" when the run has seasons, and the name of a chapter: its number
  /// is only its place in the list.
  final String? place;
  final double progress;
  final Duration? left;

  /// Where a film starts.
  final Duration at;
}

/// [read] is whether the chapter [item] was left in is marked as read.
MainAction mainActionOf(
  HistoryItem? item, {
  required bool reader,
  bool read = false,
  KnownRun run = const KnownRun(),
}) {
  final first = reader
      ? null
      : firstEpisodeToPlay(run.episodes, total: run.total);
  final number = item?.episodeNumber;
  if (item == null ||
      (item.positionMs <= 0 && number == null && item.episodeIndex == null)) {
    return MainAction(MainActionKind.start, reader: reader, episode: first);
  }

  final entry = continueEntry(item, read: read);
  final next = entry?.nextEpisode;
  final over =
      entry == null ||
      next != null ||
      (isReading(item) && isChapterOver(item, read: read));
  if (!over) {
    return MainAction(
      MainActionKind.resume,
      reader: reader,
      episode: number,
      place: isReading(item) ? _named(item.episodeLabel) : item.place,
      progress: item.progress,
      left: reader || item.durationMs <= 0
          ? null
          : Duration(milliseconds: item.durationMs - item.positionMs),
      at: Duration(milliseconds: item.positionMs),
    );
  }

  if (item.nextEpisode == null && item.isSerial && number != null) {
    final later = run.after(number);
    if (later != null) {
      return MainAction(
        MainActionKind.next,
        reader: reader,
        episode: later.episode,
        place: reader
            ? _named(later.label)
            : later.season == null
            ? null
            : later.numberLabel,
      );
    }
  }
  if (next == null || (item.nextEpisode == null && run._whole)) {
    return MainAction(MainActionKind.again, reader: reader, episode: first);
  }
  return MainAction(
    MainActionKind.next,
    reader: reader,
    episode: next,
    place: entry?.place,
  );
}

String? _named(String? name) {
  final text = name?.trim() ?? '';
  return text.isEmpty ? null : text;
}
