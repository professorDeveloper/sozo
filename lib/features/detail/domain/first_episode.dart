import 'package:soplay/features/detail/domain/entities/episode_entity.dart';

/// Where Play starts a series nobody has started: its first episode, specials
/// aside. Null when that can't be told — part of a long run that doesn't
/// begin at the beginning — and the list opens instead.
int? firstEpisodeToPlay(List<EpisodeEntity> episodes, {int total = 0}) {
  int? first;
  for (final e in episodes) {
    if (e.season == 0) continue;
    if (first == null || e.episode < first) first = e.episode;
  }
  if (first == null) return null;
  return first <= 1 || episodes.length >= total ? first : null;
}
