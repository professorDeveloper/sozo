import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';

/// Finds the episode of a run a history row is about.
///
/// Its number is enough until the run is numbered anew: a row from when every
/// season started at 1 says 4 for S1 E4 and S3 E4 alike, and a chapter's place
/// moves when an extra is filed before it. Its label and place still tell.
class HistoryEpisodes {
  HistoryEpisodes(this.episodes);

  final List<EpisodeEntity> episodes;

  late final Map<int, EpisodeEntity> _byNumber = {
    for (final e in episodes.reversed) e.episode: e,
  };
  late final Map<String, List<EpisodeEntity>> _byLabel = () {
    final out = <String, List<EpisodeEntity>>{};
    for (final e in episodes) {
      (out[e.label.trim()] ??= []).add(e);
    }
    return out;
  }();

  EpisodeEntity? of(HistoryItem item) {
    // Not among these: the run may only be loaded in part, and a name found
    // in that part proves nothing.
    final numbered = _byNumber[item.episodeNumber];
    if (numbered == null) return null;
    final label = item.episodeLabel?.trim() ?? '';
    final place = item.place;
    final fits = _fits(numbered, place);
    if (fits && (label.isEmpty || numbered.label.trim() == label)) {
      return numbered;
    }

    final named = label.isEmpty ? null : _byLabel[label];
    final there = (named ?? (fits ? const <EpisodeEntity>[] : episodes)).where(
      (e) => e.season != null && e.numberLabel == place,
    );
    if (there.isNotEmpty) return there.first;
    // A chapter is listed once per translation group, under one name.
    return named?.reduce(
          (a, b) => _distance(b, numbered) < _distance(a, numbered) ? b : a,
        ) ??
        numbered;
  }

  /// The second form is what a row said while a season's episodes were shown
  /// by their number in the whole run.
  static bool _fits(EpisodeEntity e, String? place) =>
      place == null ||
      e.season == null ||
      e.numberLabel == place ||
      'S${e.season} E${e.episode}' == place;

  static int _distance(EpisodeEntity a, EpisodeEntity b) =>
      (a.episode - b.episode).abs();
}
