import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';

/// One title on the Continue Watching shelf.
class ContinueEntry {
  const ContinueEntry(this.item, {this.nextEpisode});

  /// The latest thing watched of the title.
  final HistoryItem item;

  /// Set when [item] is an episode that is over: the number to play instead.
  final int? nextEpisode;

  /// Nothing of the episode on offer has been watched yet.
  bool get isUpNext =>
      nextEpisode != null ||
      (item.isSerial && item.positionMs == 0 && item.durationMs == 0);

  int? get episode => nextEpisode ?? item.episodeNumber;

  /// "S2 E5" when the run has seasons.
  String? get place => nextEpisode != null ? item.nextPlace : item.place;

  double get progress => nextEpisode != null ? 0 : item.progress;

  Duration? get left => isUpNext || item.durationMs <= 0
      ? null
      : Duration(milliseconds: item.durationMs - item.positionMs);
}

/// What the shelf shows, newest first and one row a title.
///
/// A finished episode offers the one after it. The player writes that row
/// itself when an episode plays to its end, but most people leave during the
/// credits, and then Continue took them back to the credits.
List<ContinueEntry> continueWatching(Iterable<HistoryItem> items) {
  final latest = <String, HistoryItem>{};
  for (final item in items) {
    final seen = latest[item.contentUrl];
    if (seen == null || item.watchedAt > seen.watchedAt) {
      latest[item.contentUrl] = item;
    }
  }
  final sorted = latest.values.toList()
    ..sort((a, b) => b.watchedAt.compareTo(a.watchedAt));
  return [
    for (final item in sorted)
      ?continueEntry(item),
  ];
}

/// What to offer after [item], or null when there is nothing left of it.
ContinueEntry? continueEntry(HistoryItem item) {
  if (!item.isSerial) {
    return item.progress >= _over ? null : ContinueEntry(item);
  }
  final number = item.episodeNumber;
  // A reader counts pages in the fields the player uses for milliseconds.
  final video =
      item.mediaType == null && item.provider.contentMode == ContentMode.video;
  if (!video || number == null || !isOver(item)) return ContinueEntry(item);
  final next = item.nextEpisode;
  if (next == null && item.isFinale) return null;
  return ContinueEntry(item, nextEpisode: next ?? number + 1);
}

const double _over = 0.95;

/// Whether all that is left of an episode is its credits.
bool isOver(HistoryItem item) {
  if (item.progress >= _over) return true;
  const long = Duration(minutes: 10);
  const credits = Duration(seconds: 100);
  return item.durationMs >= long.inMilliseconds &&
      item.durationMs - item.positionMs <= credits.inMilliseconds;
}
