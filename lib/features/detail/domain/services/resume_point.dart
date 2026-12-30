import 'package:soplay/features/detail/domain/services/alternate_source_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/domain/continue_watching.dart';

/// Where another source should pick a title up: the episode Continue would
/// offer, and the position when that is the episode that was left.
class ResumePoint {
  const ResumePoint({this.episode, this.place, this.at = Duration.zero});

  /// [read] is whether the chapter [item] was left in is marked as read.
  factory ResumePoint.of(HistoryItem? item, {bool read = false}) {
    if (item == null) return const ResumePoint();
    final entry = continueEntry(item, read: read);
    final shown = entry ?? ContinueEntry(item);
    return ResumePoint(
      episode: shown.episode,
      place: _seasonOf(shown.place),
      at: entry == null || entry.nextEpisode != null
          ? Duration.zero
          : Duration(milliseconds: item.positionMs),
    );
  }

  final int? episode;

  /// The episode as a season and its number there, when the run has seasons.
  final SeasonEpisode? place;
  final Duration at;

  static final RegExp _place = RegExp(r'^S(\d+) E(\d+)$');

  static SeasonEpisode? _seasonOf(String? place) {
    final match = _place.firstMatch(place ?? '');
    if (match == null) return null;
    return (season: int.parse(match[1]!), number: int.parse(match[2]!));
  }
}
