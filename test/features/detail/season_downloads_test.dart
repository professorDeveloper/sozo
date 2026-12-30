import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/episode_seasons.dart';
import 'package:soplay/features/detail/domain/season_downloads.dart';
import 'package:soplay/features/download/domain/entities/download_item.dart';

import '../download/offline_fakes.dart';

const _url = 'https://old.test/show';

void main() {
  final run = EpisodeSeasons.number([
    for (var s = 1; s <= 3; s++)
      for (var n = 1; n <= 5; n++)
        EpisodeEntity(episode: n, label: 'S$s E$n', mediaRef: '', season: s),
  ]);

  List<(int?, int?)> moves(List<DownloadItem> saved, List<EpisodeEntity> run) {
    final byId = {for (final d in saved) d.id: d};
    return [
      for (final m in seasonDownloadMoves(_url, run, (id) => byId[id]))
        (m.from.episodeNumber, m.to.episodeNumber),
    ];
  }

  test('an episode filed under its number in the season gets its own', () {
    final saved = [
      episode(4, label: 'S3 E4'),
      episode(2, label: 'S1 E2'),
      episode(3, label: 'S2 E3'),
    ];
    expect(moves(saved, run), [(4, 14), (3, 8)]);
  });

  test('labels that every season repeats say nothing, and nothing moves', () {
    final same = EpisodeSeasons.number([
      for (var s = 1; s <= 2; s++)
        for (var n = 1; n <= 5; n++)
          EpisodeEntity(
            episode: n,
            label: 'Episode $n',
            mediaRef: '',
            season: s,
          ),
    ]);
    expect(moves([episode(4, label: 'Episode 4')], same), isEmpty);
  });

  test('a run that always numbered on keeps every download', () {
    final on = EpisodeSeasons.number([
      for (var n = 1; n <= 5; n++)
        EpisodeEntity(episode: n, label: 'S1E$n', mediaRef: '', season: 1),
      for (var n = 1; n <= 5; n++)
        EpisodeEntity(episode: 5 + n, label: 'S2E$n', mediaRef: '', season: 2),
    ]);
    expect(
      moves([episode(1, label: 'S1E1'), episode(6, label: 'S2E1')], on),
      isEmpty,
    );
  });
}
