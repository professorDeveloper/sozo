import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/entities/season_info.dart';
import 'package:soplay/features/detail/domain/episode_seasons.dart';

/// A season of the run on screen: what the source has of it, how much of that
/// is watched, and what the catalogue says about it.
class RunSeason {
  const RunSeason({
    required this.number,
    required this.count,
    this.watched = 0,
    this.info,
  });

  final int number;
  final int count;
  final int watched;
  final SeasonInfo? info;

  double get progress => count == 0 ? 0 : (watched / count).clamp(0, 1);
}

/// The seasons of [episodes], or nothing when there is only one to choose.
List<RunSeason> runSeasons(
  List<EpisodeEntity> episodes, {
  Set<int> watched = const {},
  List<SeasonInfo> known = const [],
}) {
  final seasons = EpisodeSeasons.of(episodes);
  if (seasons.length < 2) return const [];
  final seen = <int, int>{};
  for (final e in episodes) {
    final s = e.season;
    if (s != null && watched.contains(e.episode)) seen[s] = (seen[s] ?? 0) + 1;
  }
  return [
    for (final (number, count) in seasons)
      RunSeason(
        number: number,
        count: count,
        watched: seen[number] ?? 0,
        info: known.where((i) => i.number == number).firstOrNull,
      ),
  ];
}

/// The season a run opens on: the one [current] is in, else the first.
int? openSeason(List<EpisodeEntity> episodes, int? current) {
  final seasons = EpisodeSeasons.of(episodes);
  if (seasons.length < 2) return null;
  final at = episodes.where((e) => e.episode == current).firstOrNull?.season;
  return at ?? seasons.first.$1;
}
