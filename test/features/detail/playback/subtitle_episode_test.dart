import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/playback/subtitle_episode.dart';

EpisodeEntity _ep(
  int episode, {
  String label = '',
  int? season,
  int? numberInSeason,
}) => EpisodeEntity(
  episode: episode,
  label: label,
  mediaRef: 'ref',
  season: season,
  numberInSeason: numberInSeason,
);

void main() {
  test('the second season starts at one, wherever it is in the run', () {
    expect(
      subtitleEpisodeOf(
        _ep(11, label: 'Chapter 1', season: 2, numberInSeason: 1),
        title: 'Made-up series',
      ),
      (season: 2, episode: 1),
    );
  });

  test('what the source says of the season wins over the label', () {
    expect(
      subtitleEpisodeOf(
        _ep(14, label: 'Season 1 finale, again', season: 2, numberInSeason: 4),
        title: 'Made-up series',
      ),
      (season: 2, episode: 4),
    );
  });

  test('a list of one season goes by its label, then the title', () {
    expect(subtitleEpisodeOf(_ep(5, label: 'S3 E5'), title: 'Made-up series'), (
      season: 3,
      episode: 5,
    ));
    expect(
      subtitleEpisodeOf(_ep(5, label: '5-qism'), title: 'Made-up 2 fasl'),
      (season: 2, episode: 5),
    );
    expect(subtitleEpisodeOf(_ep(5, label: 'Five'), title: '3 Body Trouble'), (
      season: null,
      episode: 5,
    ));
  });

  test('specials keep their season', () {
    expect(
      subtitleEpisodeOf(
        _ep(1, season: 0, numberInSeason: 1),
        title: 'Made-up series',
      ),
      (season: 0, episode: 1),
    );
  });
}
