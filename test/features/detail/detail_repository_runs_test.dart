// What the repository hands the list: a server run with seasons whole and
// numbered on, and an extension's answer without asking for it twice.
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/detail/data/datasources/detail_data_source.dart';
import 'package:soplay/features/detail/data/models/playback_model.dart';
import 'package:soplay/features/detail/data/repositories/detail_repository_impl.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/extensions/data/mangayomi_bridge.dart';
import 'package:soplay/features/stremio/data/stremio_bridge.dart';

class _Hive implements HiveService {
  @override
  String getCurrentProvider() => '';
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Mangayomi implements MangayomiBridge {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Stremio implements StremioBridge {
  int loads = 0;
  Map<String, dynamic> answer = {
    'title': 'Show',
    'episodes': [
      {'episode': 1, 'label': 'One', 'mediaRef': 'a'},
      {'episode': 2, 'label': 'Two', 'mediaRef': 'b'},
    ],
  };

  @override
  Future<Map<String, dynamic>> load(String id, String contentUrl) async {
    loads++;
    return answer;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Server extends DetailDataSource {
  _Server(this.rows, {this.failsAt}) : super(dio: Dio());

  final List<Map<String, dynamic>> rows;
  final int? failsAt;
  final List<(int, int, String)> asked = [];

  @override
  Future<PlaybackModel> getEpisodes(
    String contentUrl, {
    int page = 1,
    int size = 100,
    String sort = 'asc',
    String? provider,
    bool fresh = false,
  }) async {
    asked.add((page, size, sort));
    if (page == failsAt) throw Exception('page $page is down');
    final all = sort == 'desc' ? rows.reversed.toList() : rows;
    return PlaybackModel.fromJson({
      'provider': provider,
      'contentUrl': contentUrl,
      'isSerial': true,
      'episodes': all.skip((page - 1) * size).take(size).toList(),
      'page': page,
      'size': size,
      'total': all.length,
      'totalPages': (all.length / size).ceil(),
      'sort': sort,
    });
  }
}

Map<String, dynamic> _row(int n, {int? season}) => {
  'episode': n,
  'label': season == null ? 'Episode $n' : 'S$season E$n',
  'mediaRef': '$season-$n',
  'season': ?season,
};

DetailRepositoryImpl _repo({
  DetailDataSource? server,
  StremioBridge? stremio,
}) => DetailRepositoryImpl(
  server ?? DetailDataSource(dio: Dio()),
  mangayomi: _Mangayomi(),
  stremio: stremio,
  hive: _Hive(),
);

PlaybackEntity _value(Result<PlaybackEntity> r) => r.getOrNull()!;

void main() {
  group('a server run with seasons', () {
    final breakingBad = [
      for (final (season, count) in const [(1, 7), (2, 13), (3, 13)])
        for (var n = 1; n <= count; n++) _row(n, season: season),
    ];

    test('has a number for every episode', () async {
      final repo = _repo(server: _Server(breakingBad));
      final run = _value(await repo.getEpisodes('u', provider: 'cinestream'));
      expect(
        [for (final e in run.episodes) e.episode],
        [for (var n = 1; n <= 33; n++) n],
      );
      final EpisodeEntity s3e4 = run.episodes.singleWhere(
        (e) => e.label == 'S3 E4',
      );
      expect((s3e4.episode, s3e4.numberLabel), (24, 'S3 E4'));
    });

    test('comes whole, whichever page is asked for', () async {
      final server = _Server([
        for (var s = 1; s <= 8; s++)
          for (var n = 1; n <= 100; n++) _row(n, season: s),
      ]);
      final repo = _repo(server: server);
      for (final page in [1, 3]) {
        server.asked.clear();
        final run = _value(
          await repo.getEpisodes('u', provider: 'x', page: page),
        );
        expect(run.episodes, hasLength(800));
        expect((run.page, run.totalPages, run.total), (1, 1, 800));
        expect(server.asked.skip(1), [(1, 500, 'asc'), (2, 500, 'asc')]);
      }
    });

    test('newest first counts down through the seasons', () async {
      final repo = _repo(server: _Server(breakingBad));
      final run = _value(
        await repo.getEpisodes('u', provider: 'x', sort: 'desc'),
      );
      expect(run.episodes.first.numberLabel, 'S3 E13');
      expect(run.episodes.last.numberLabel, 'S1 E1');
    });

    test('is a failure when a page of it cannot be had', () async {
      final server = _Server([
        for (var s = 1; s <= 8; s++)
          for (var n = 1; n <= 100; n++) _row(n, season: s),
      ], failsAt: 2);
      final result = await _repo(
        server: server,
      ).getEpisodes('u', provider: 'x');
      expect(result, isA<Failure<PlaybackEntity>>());
    });
  });

  test('a server run without seasons is still paged', () async {
    final server = _Server([for (var n = 1; n <= 250; n++) _row(n)]);
    final run = _value(
      await _repo(server: server).getEpisodes('u', provider: 'x', page: 2),
    );
    expect(run.episodes.first.episode, 101);
    expect((run.page, run.totalPages), (2, 3));
    expect(server.asked, [(2, 100, 'asc')]);
  });

  group('an extension is asked once', () {
    late _Stremio stremio;
    late DetailRepositoryImpl repo;
    setUp(() {
      stremio = _Stremio();
      repo = _repo(stremio: stremio);
    });

    test('for the page and its episodes, in turn or at once', () async {
      await repo.getDetail('u', provider: 'st:1');
      await repo.getEpisodes('u', provider: 'st:1');
      await repo.getEpisodes('u', provider: 'st:1', sort: 'desc');
      expect(stremio.loads, 1);

      await Future.wait([
        repo.getDetail('v', provider: 'st:1'),
        repo.getEpisodes('v', provider: 'st:1'),
      ]);
      expect(stremio.loads, 2);
    });

    test('again when asked for a fresh answer', () async {
      await repo.getDetail('u', provider: 'st:1');
      await repo.getDetail('u', provider: 'st:1', fresh: true);
      expect(stremio.loads, 2);
      await repo.getEpisodes('u', provider: 'st:1');
      expect(stremio.loads, 2);
    });

    test('again after a failure, or an answer without episodes', () async {
      stremio.answer = {'error': 'Cloudflare'};
      await repo.getDetail('u', provider: 'st:1');
      stremio.answer = {'title': 'Show', 'episodes': const []};
      await repo.getDetail('u', provider: 'st:1');
      await repo.getEpisodes('u', provider: 'st:1');
      expect(stremio.loads, 3);
    });
  });
}
