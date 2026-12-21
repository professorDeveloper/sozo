import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/first_episode.dart';

EpisodeEntity _e(int n, {int? season}) =>
    EpisodeEntity(episode: n, label: '$n', mediaRef: 'r$n', season: season);

void main() {
  test('starts at the first episode, whichever way the source lists them', () {
    expect(firstEpisodeToPlay([_e(1), _e(2), _e(3)], total: 3), 1);
    expect(firstEpisodeToPlay([_e(3), _e(2), _e(1)], total: 3), 1);
    expect(firstEpisodeToPlay([_e(0), _e(1)], total: 2), 0);
  });

  test('a series that starts late still starts at its first', () {
    expect(firstEpisodeToPlay([_e(14), _e(13)], total: 2), 13);
  });

  test('specials are not the start', () {
    expect(
      firstEpisodeToPlay([_e(1, season: 0), _e(2, season: 1)], total: 2),
      2,
    );
    expect(firstEpisodeToPlay([_e(1, season: 0)], total: 1), isNull);
  });

  test('the newest page of a long run is not a place to start', () {
    expect(firstEpisodeToPlay([_e(1100), _e(1099)], total: 1100), isNull);
    expect(firstEpisodeToPlay(const [], total: 0), isNull);
  });
}
