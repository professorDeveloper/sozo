import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/detail/domain/episode_seasons.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/notifications/data/services/notification_service.dart';
import 'package:soplay/features/tracker/data/follow_service.dart';
import 'package:soplay/features/tracker/data/release_inbox.dart';
import 'package:soplay/features/tracker/domain/entities/followed_title.dart';
import 'package:soplay/features/tracker/domain/follow_coverage.dart';

class _Hive implements HiveService {
  List<Map<String, dynamic>> raw = [];

  @override
  List<Map<String, dynamic>> getFollowedRaw() => [
    for (final e in raw) {...e},
  ];

  @override
  Future<void> setFollowedRaw(List<Map<String, dynamic>> items) async =>
      raw = items;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Seasons as a source lists them, each starting at 1, numbered as the
/// repository hands them on.
class _Seasons implements GetEpisodesUseCase {
  Map<int, int> seasons = {};

  @override
  Future<Result<PlaybackEntity>> call(
    String contentUrl, {
    int page = 1,
    int size = 100,
    String sort = 'asc',
    String? provider,
    bool fresh = false,
  }) async => Success(
    PlaybackEntity(
      provider: 'p1',
      contentUrl: contentUrl,
      isSerial: true,
      episodes: EpisodeSeasons.number([
        for (final MapEntry(key: s, value: count) in seasons.entries)
          for (var n = 1; n <= count; n++)
            EpisodeEntity(
              episode: n,
              label: 'S$s E$n',
              mediaRef: 'r$s-$n',
              season: s,
            ),
      ]),
      videoSources: const [],
      playerSrc: '',
      headers: const {},
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Notifications implements NotificationService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Server implements FollowChangeSink {
  final counts = <int?>[];

  @override
  void followed(FollowedTitle title) {}
  @override
  void unfollowed(FollowedTitle title) {}
  @override
  void patched(FollowedTitle title, {bool? notify, int? lastEpisodeCount}) =>
      counts.add(lastEpisodeCount);
}

void main() {
  late _Hive hive;
  late _Seasons source;
  late _Server server;
  late FollowService follow;

  setUp(() {
    hive = _Hive();
    source = _Seasons();
    server = _Server();
    follow = FollowService(
      hive: hive,
      getEpisodes: source,
      notifications: _Notifications(),
    )..sink = server;
  });

  FollowedTitle title() => follow.list().single;

  void store({
    int last = 0,
    int? listed,
    bool download = false,
    String provider = 'p1',
  }) => hive.raw = [
    FollowedTitle(
      contentUrl: 'u',
      provider: provider,
      title: 'T',
      thumbnail: '',
      lastEpisodeCount: last,
      sourceCount: listed,
      autoDownload: download,
      autoDownloadFrom: download ? last : 0,
    ).toJson(),
  ];

  Future<List<({int from, int to})>> check({
    void Function(FollowedTitle, List<EpisodeEntity>)? onChecked,
  }) async {
    final grown = <({int from, int to})>[];
    await follow.checkForUpdates(
      notify: false,
      onGrown: (g) async => grown.add((from: g.fromEpisode, to: g.episode)),
      onChecked: onChecked,
    );
    return grown;
  }

  test('a count from before the update is no crowd of new episodes', () async {
    // Counted by the longest season: 24.
    store(last: 24, download: true);
    source.seasons = {1: 24, 2: 24, 3: 9};
    FollowedTitle? checked;
    expect(await check(onChecked: (t, _) => checked = t), isEmpty);
    expect(checked!.autoDownloadFrom, 57, reason: 'no back catalogue');
    expect(title().lastEpisodeCount, 57);
    expect(title().sourceCount, 24);
    expect(title().autoDownloadFrom, 57);
  });

  test('from then on the next episode of the season is news', () async {
    store(last: 57, listed: 24);
    source.seasons = {1: 24, 2: 24, 3: 10};
    expect(await check(), [(from: 58, to: 58)]);
    expect(title().lastEpisodeCount, 58);
  });

  test('the server is told the number it counts by', () async {
    store(last: 57, listed: 24);
    source.seasons = {1: 24, 2: 24, 3: 10};
    await check();
    expect(server.counts, [24]);
    expect(title().toRemote()['lastEpisodeCount'], 24);
    expect(WatchedTitle.of(title(), notify: true).count, 24);
  });

  test(
    'a second season that starts is news for a title first seen with one',
    () async {
      store();
      source.seasons = {1: 10};
      await check();
      expect(title().lastEpisodeCount, 10);
      source.seasons = {1: 10, 2: 8};
      expect(await check(), [(from: 11, to: 18)]);
    },
  );

  test('specials are not the newest episode', () async {
    store(last: 12, listed: 12);
    source.seasons = {0: 30, 1: 12};
    expect(await check(), isEmpty);
    source.seasons = {0: 30, 1: 13};
    expect(await check(), [(from: 13, to: 13)]);
    expect(title().lastEpisodeCount, 13);
  });

  test('a count that had the specials in it starts over', () async {
    // 10 episodes and 20 specials, counted as one run of 30.
    store(last: 30, download: true, provider: 'cs:x');
    source.seasons = {0: 20, 1: 10};
    expect(await check(), isEmpty);
    expect(title().lastEpisodeCount, 10);
    expect(title().autoDownloadFrom, 10);
    source.seasons = {0: 20, 1: 11};
    expect(await check(), [(from: 11, to: 11)]);
  });

  test("the server's number is found in the run", () {
    // 7, 13, 13, 13 and 13 episodes; the fifth season goes on to 14.
    store(last: 59, listed: 13);
    expect(FollowCoverage.runNumber(title(), 14), 60);
    expect(FollowCoverage.runNumber(title(), 13), 59);
    store(last: 59, listed: 13, provider: 'cs:x');
    expect(FollowCoverage.runNumber(title(), 60), 60);
    store(last: 13);
    expect(FollowCoverage.runNumber(title(), 14), 14);
    expect(FollowCoverage.runNumber(null, 14), 14);
  });

  test('what a push told of is no news to the next check', () async {
    store(last: 59, listed: 13);
    await follow.raiseCounts({title().key: (count: 60, label: null)});
    expect(title().lastEpisodeCount, 60);
    expect(title().sourceCount, 14);
    source.seasons = {1: 7, 2: 13, 3: 13, 4: 13, 5: 14};
    expect(await check(), isEmpty);
    expect(FollowCoverage.runNumber(title(), 14), 60);
  });

  test('the merge keeps a run', () async {
    store(last: 57, listed: 24);
    await follow.adoptRemote([
      const FollowedTitle(
        contentUrl: 'u',
        provider: 'p1',
        title: 'T',
        thumbnail: '',
        lastEpisodeCount: 25,
      ),
    ]);
    expect(title().lastEpisodeCount, 57);
    expect(title().sourceCount, 24);
  });

  test('a title of one season goes on as before', () async {
    store(last: 10);
    source.seasons = {1: 12};
    expect(await check(), [(from: 11, to: 12)]);
    expect(server.counts, [12]);
    await follow.raiseCounts({title().key: (count: 13, label: null)});
    expect(title().lastEpisodeCount, 13);
    expect(title().countedAsRun, isFalse);
    expect(server.counts.last, 13);
  });
}
