import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/episode_seasons.dart';
import 'package:soplay/features/detail/domain/history_episode.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';

HistoryItem row(int? number, {String? label, String? place}) => HistoryItem(
  contentUrl: 'u',
  provider: 'p',
  title: 't',
  isSerial: true,
  episodeNumber: number,
  episodeLabel: label,
  place: place,
  watchedAt: 1,
);

EpisodeEntity ep(int n, String label, {int? season}) =>
    EpisodeEntity(episode: n, label: label, mediaRef: '$n', season: season);

void main() {
  // Two seasons of ten, each numbered from 1 by the server.
  final run = EpisodeSeasons.number([
    for (var s = 1; s <= 2; s++)
      for (var n = 1; n <= 10; n++) ep(n, 'S$s E$n', season: s),
  ]);

  test('a row from when both seasons said 4 is found by its label', () {
    final places = HistoryEpisodes(run);
    expect(places.of(row(4, label: 'S2 E4', place: 'S2 E4'))?.episode, 14);
    expect(places.of(row(4, label: 'S2 E4'))?.episode, 14);
    expect(places.of(row(4, label: 'S1 E4', place: 'S1 E4'))?.episode, 4);
  });

  test('labels that repeat in every season are told apart by the place', () {
    final same = EpisodeSeasons.number([
      for (var s = 1; s <= 2; s++)
        for (var n = 1; n <= 10; n++) ep(n, 'Episode $n', season: s),
    ]);
    final places = HistoryEpisodes(same);
    expect(places.of(row(4, label: 'Episode 4', place: 'S2 E4'))?.episode, 14);
    expect(places.of(row(4, label: 'Episode 4', place: 'S1 E4'))?.episode, 4);
  });

  test('a row written with the new number is taken at its word', () {
    final places = HistoryEpisodes(run);
    expect(places.of(row(14, label: 'S2 E4', place: 'S2 E4'))?.episode, 14);
  });

  test('a place that counted on through the seasons still fits', () {
    final numbered = EpisodeSeasons.number([
      for (var n = 1; n <= 10; n++) ep(n, 'S1E$n · a', season: 1),
      for (var n = 1; n <= 12; n++) ep(10 + n, 'S2E$n · b', season: 2),
    ]);
    final found = HistoryEpisodes(
      numbered,
    ).of(row(11, label: 'renamed since', place: 'S2 E11'));
    expect(found?.episode, 11);
    expect(found?.numberLabel, 'S2 E1');
  });

  test('a chapter is followed when an extra moves it', () {
    final places = HistoryEpisodes([
      ep(1, 'Ch. 1'),
      ep(2, 'Ch. 1.5'),
      ep(3, 'Ch. 2'),
    ]);
    expect(places.of(row(2, label: 'Ch. 2'))?.episode, 3);
  });

  test('so is one that several groups list under the same name', () {
    final places = HistoryEpisodes([
      ep(1, 'Ch. 1'),
      ep(2, 'Ch. 1.5'),
      ep(3, 'Ch. 1.5'),
      ep(4, 'Ch. 2'),
      ep(5, 'Ch. 2'),
    ]);
    expect(places.of(row(2, label: 'Ch. 2'))?.episode, 4);
  });

  test('a name on the loaded page is not taken for an episode past it', () {
    final places = HistoryEpisodes([ep(1, 'Pilot'), ep(2, 'Recap')]);
    expect(places.of(row(150, label: 'Recap')), isNull);
  });

  test('a label the list no longer has leaves the number', () {
    final places = HistoryEpisodes([ep(1, 'Pilot'), ep(2, 'Two')]);
    expect(places.of(row(2, label: 'Episode 2'))?.episode, 2);
    expect(places.of(row(9, label: 'Episode 9')), isNull);
    expect(places.of(row(2))?.episode, 2);
  });
}
