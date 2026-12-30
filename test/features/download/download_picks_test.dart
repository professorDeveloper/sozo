import 'package:flutter_test/flutter_test.dart';

import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/download/domain/download_picks.dart';

EpisodeEntity _ep(int n, {int? season, int? inSeason}) => EpisodeEntity(
  episode: n,
  label: '$n',
  mediaRef: 'r$n',
  season: season,
  numberInSeason: inSeason,
);

List<int> _numbers(List<EpisodeEntity> list) => [
  for (final e in list) e.episode,
];

void main() {
  final two = [
    for (var i = 1; i <= 12; i++) _ep(i, season: 1, inSeason: i),
    for (var i = 1; i <= 12; i++) _ep(12 + i, season: 2, inSeason: i),
  ];

  DownloadPicks of(
    List<EpisodeEntity> run, {
    int? current,
    Set<int> watched = const {},
    Set<int> here = const {},
    bool whole = true,
  }) => DownloadPicks.of(
    run,
    current: current,
    watched: watched,
    here: here,
    whole: whole,
  );

  test('the next five, from the one being watched', () {
    final picks = of(
      two,
      current: 11,
      watched: {for (var i = 1; i < 11; i++) i},
    );
    expect(_numbers(picks.next), [11, 12, 13, 14, 15]);
    expect(picks.seasonNumber, 1);
    expect(_numbers(picks.season), [for (var i = 1; i <= 12; i++) i]);
    expect(_numbers(picks.unwatched), [for (var i = 11; i <= 24; i++) i]);
  });

  test('what is on the device is not asked for again', () {
    final picks = of(two, current: 11, here: {11, 12, 14});
    expect(_numbers(picks.next), [13, 15, 16, 17, 18]);
    expect(_numbers(picks.season), [for (var i = 1; i <= 10; i++) i]);
  });

  test('nor what was watched, except the one being watched', () {
    final picks = of(two, current: 5, watched: {5, 6, 7});
    expect(_numbers(picks.next), [5, 8, 9, 10, 11]);
  });

  test('two names for the same episodes are one choice', () {
    final short = [for (var i = 1; i <= 4; i++) _ep(i)];
    final picks = of(short, current: 1);
    expect(picks.next, hasLength(4));
    expect(picks.season, isEmpty);
    expect(picks.unwatched, isEmpty);
  });

  test('a run known in part offers only what comes next', () {
    final picks = of(two, current: 14, whole: false);
    expect(picks.next, hasLength(5));
    expect(picks.season, isEmpty);
    expect(picks.unwatched, isEmpty);
  });

  test('a list turned round is downloaded in order', () {
    expect(_numbers(of(two.reversed.toList(), current: 3).next), [
      3,
      4,
      5,
      6,
      7,
    ]);
  });

  test('nothing left is nothing to offer', () {
    final all = {for (final e in two) e.episode};
    expect(of(two, current: 1, here: all).isEmpty, isTrue);
  });
}
