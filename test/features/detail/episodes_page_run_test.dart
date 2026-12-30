// What the episode list does with a run: where a tap starts, what it hands
// over, and what sorting, jumping and searching leave on screen.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/detail/data/watched_episodes.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/entities/episodes_args.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/detail/domain/entities/player_args.dart';
import 'package:soplay/features/detail/domain/episode_seasons.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/detail/presentation/pages/episodes_page.dart';
import 'package:soplay/features/download/data/download_batch_queue.dart';
import 'package:soplay/features/download/domain/usecases/download_request_builder.dart';
import 'package:soplay/features/download/domain/usecases/enqueue_download_usecase.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/manga/domain/entities/reader_args.dart';

import '../download/offline_fakes.dart';

const _url = 'https://old.test/show';

class _Hive implements HiveService {
  @override
  bool get askEngineOnPlay => false;
  @override
  bool get isIncognito => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Nothing implements EnqueueDownloadUseCase, DownloadRequestBuilder {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Server implements GetEpisodesUseCase {
  final List<(int, String)> asked = [];
  Completer<Result<PlaybackEntity>>? held;
  bool down = false;
  int total = 300;

  @override
  Future<Result<PlaybackEntity>> call(
    String contentUrl, {
    int page = 1,
    int size = 100,
    String sort = 'asc',
    String? provider,
    bool fresh = false,
  }) {
    asked.add((page, sort));
    final wait = held;
    if (wait != null) {
      held = null;
      return wait.future;
    }
    return Future.value(
      down ? Failure(Exception('offline')) : answer(page, sort),
    );
  }

  Result<PlaybackEntity> answer(int page, String sort) => Success(
    PlaybackEntity(
      provider: 'src',
      contentUrl: _url,
      isSerial: true,
      episodes: [
        for (var i = (page - 1) * 100; i < page * 100 && i < total; i++)
          _ep(sort == 'desc' ? total - i : i + 1),
      ],
      videoSources: const [],
      playerSrc: null,
      headers: const {},
      page: page,
      total: total,
      totalPages: (total / 100).ceil(),
      sort: sort,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

EpisodeEntity _ep(int n, {int? season, String? label, String? group}) =>
    EpisodeEntity(
      episode: n,
      label: label ?? 'Title $n',
      mediaRef: '$n',
      season: season,
      scanlator: group,
    );

void main() {
  late HistoryService history;
  late _Server server;
  late MemoryDownloads downloads;
  Object? opened;

  setUp(() async {
    await getIt.reset();
    await Hive.openBox(AppConstants.historyBox, bytes: Uint8List(0));
    await Hive.openBox(AppConstants.settingsBox, bytes: Uint8List(0));
    history = HistoryService();
    server = _Server();
    downloads = MemoryDownloads();
    opened = null;
    getIt
      ..registerSingleton<HiveService>(_Hive())
      ..registerSingleton<HistoryService>(history)
      ..registerSingleton<WatchedEpisodes>(
        WatchedEpisodes(history: history, report: (_, _) async {}),
      )
      ..registerSingleton<GetDownloadsUseCase>(GetDownloadsUseCase(downloads))
      ..registerSingleton<EnqueueDownloadUseCase>(_Nothing())
      ..registerSingleton<DownloadRequestBuilder>(_Nothing())
      ..registerSingleton<DownloadBatchQueue>(
        DownloadBatchQueue(
          builder: _Nothing(),
          enqueue: _Nothing(),
          downloads: GetDownloadsUseCase(downloads),
        ),
      )
      ..registerSingleton<GetEpisodesUseCase>(server);
  });

  tearDown(() async {
    await getIt.reset();
    await Hive.close();
  });

  Future<void> open(
    WidgetTester tester,
    List<EpisodeEntity> episodes, {
    String provider = 'src',
    int? total,
    bool resume = false,
    int? play,
    bool counted = false,
  }) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final args = EpisodesArgs(
      title: 'Show',
      contentUrl: _url,
      provider: provider,
      episodes: episodes,
      total: total ?? episodes.length,
      totalPages: ((total ?? 1) / 100).ceil(),
      resumeFromHistory: resume,
      playEpisode: play,
      playFromHistory: counted,
    );
    GoRoute capture(String path) => GoRoute(
      path: path,
      builder: (_, state) {
        opened = state.extra;
        return const Scaffold(body: Text('opened'));
      },
    );
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => EpisodesPage(args: args),
            ),
            capture('/player'),
            capture('/reader'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> watch(
    int episode, {
    int at = 0,
    int position = 1800000,
    String? label,
    String? place,
    String provider = 'src',
    String? mediaType,
    int duration = 2700000,
  }) => history.save(
    HistoryItem(
      contentUrl: _url,
      provider: provider,
      title: 'Show',
      isSerial: true,
      episodeNumber: episode,
      episodeLabel: label ?? 'Title $episode',
      place: place,
      positionMs: position,
      durationMs: duration,
      watchedAt: at,
      mediaType: mediaType,
    ),
  );

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  group('an episode left half-way', () {
    testWidgets('goes on from there, though another was watched since', (
      tester,
    ) async {
      await watch(3, at: 1);
      await watch(5, at: 2, position: 60000);
      await open(tester, [for (var n = 1; n <= 6; n++) _ep(n)]);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(2));

      await tapText(tester, 'Title 3');
      final args = opened! as PlayerArgs;
      expect(args.initialEpisodeIndex, 2);
      expect(args.resumePosition, const Duration(minutes: 30));
    });

    testWidgets('starts over once it is finished', (tester) async {
      await watch(3, at: 1, position: 2690000);
      await open(tester, [for (var n = 1; n <= 6; n++) _ep(n)]);
      await tapText(tester, 'Title 3');
      expect((opened! as PlayerArgs).resumePosition, Duration.zero);
    });

    testWidgets('a chapter opens where it was left, or asks the reader', (
      tester,
    ) async {
      await watch(
        1,
        provider: 'mn:1',
        label: 'Ch. 1',
        position: 4,
        duration: 20,
        mediaType: 'manga',
      );
      await open(tester, [
        _ep(1, label: 'Ch. 1'),
        _ep(2, label: 'Ch. 2'),
      ], provider: 'mn:1');
      await tapText(tester, 'Ch. 1');
      expect((opened! as ReaderArgs).resumePage, 4);
    });
  });

  testWidgets('Newest first still hands over the first episode first', (
    tester,
  ) async {
    await open(tester, [for (var n = 1; n <= 8; n++) _ep(n)]);
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pumpAndSettle();
    expect(server.asked, isEmpty, reason: 'the whole run is already here');
    expect(
      tester.getTopLeft(find.text('Title 8')).dy,
      lessThan(tester.getTopLeft(find.text('Title 1')).dy),
    );

    await tapText(tester, 'Title 5');
    final args = opened! as PlayerArgs;
    expect(
      [for (final e in args.episodes) e.episode],
      [for (var n = 1; n <= 8; n++) n],
    );
    expect((args.initialEpisodeIndex, args.windowStart), (4, 0));
    expect(args.sort, 'asc');
  });

  group('a run with seasons', () {
    final run = EpisodeSeasons.number([
      for (var s = 1; s <= 2; s++)
        for (var n = 1; n <= 10; n++) _ep(n, season: s, label: 'S$s-$n'),
    ]);

    testWidgets('a typed number finds it in every season, this one first', (
      tester,
    ) async {
      await watch(14, label: 'S2-4', place: 'S2 E4');
      await open(tester, run);
      await tester.enterText(find.byType(TextField), '3');
      await tester.pumpAndSettle();
      expect(find.text('recap.code_season_episode'), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('S2-3')).dy,
        lessThan(tester.getTopLeft(find.text('S1-3')).dy),
      );
    });

    testWidgets('Continue finds the season an old row was about', (
      tester,
    ) async {
      await watch(4, label: 'S2-4', place: 'S2 E4');
      await open(tester, run, resume: true);
      final args = opened! as PlayerArgs;
      expect(args.episodes[args.initialEpisodeIndex].numberLabel, 'S2 E4');
      expect(args.resumePosition, const Duration(minutes: 30));
    });

    testWidgets('and what comes after it, once that one is over', (
      tester,
    ) async {
      await watch(4, label: 'S2-4', place: 'S2 E4', position: 2690000);
      await open(tester, run, play: 5, counted: true);
      final args = opened! as PlayerArgs;
      expect(args.episodes[args.initialEpisodeIndex].numberLabel, 'S2 E5');
    });

    testWidgets("a link's episode is the one it names", (tester) async {
      await watch(4, label: 'S2-4', place: 'S2 E4', position: 2690000);
      await open(tester, run, play: 5);
      final args = opened! as PlayerArgs;
      expect(args.episodes[args.initialEpisodeIndex].numberLabel, 'S1 E5');
    });

    testWidgets('a download filed under the season number is moved', (
      tester,
    ) async {
      downloads.put(episode(4, label: 'S2-4'));
      await open(tester, run);
      expect(downloads.items().single.episodeNumber, 14);
    });
  });

  group('chapters', () {
    final chapters = [
      _ep(1, label: 'Ch. 1', group: 'Flame'),
      _ep(2, label: 'Ch. 1', group: 'Asura'),
      _ep(3, label: 'Ch. 1.5', group: 'Asura'),
      _ep(4, label: 'Ch. 2', group: 'Flame'),
      _ep(5, label: 'Ch. 2', group: 'Asura'),
      for (var n = 3; n <= 12; n++) _ep(n + 3, label: 'Ch. $n', group: 'Flame'),
    ];

    testWidgets('go by their own number, on the row and in the search', (
      tester,
    ) async {
      await open(tester, chapters, provider: 'mn:1');
      expect(find.text('1.5'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '5');
      await tester.pumpAndSettle();
      expect(find.text('Ch. 5'), findsOneWidget);
      expect(find.text('Ch. 2'), findsNothing);
    });

    testWidgets('say who translated them, and are read once each', (
      tester,
    ) async {
      await open(tester, chapters, provider: 'mn:1');
      expect(find.text('Asura'), findsNWidgets(3));
      await tester.tap(find.text('Ch. 2').last);
      await tester.pumpAndSettle();
      final args = opened! as ReaderArgs;
      expect(
        [for (final c in args.chapters.take(4)) (c.label, c.scanlator)],
        [
          ('Ch. 1', 'Asura'),
          ('Ch. 1.5', 'Asura'),
          ('Ch. 2', 'Asura'),
          ('Ch. 3', 'Flame'),
        ],
      );
      expect(args.initialChapterIndex, 2);
      expect(args.resumePage, isNull);
    });
  });

  group('a paged run', () {
    List<EpisodeEntity> first() => [for (var n = 1; n <= 100; n++) _ep(n)];
    Finder scrollable() => find.byType(Scrollable).first;

    testWidgets('a page still loading is not added to a list that changed', (
      tester,
    ) async {
      await open(tester, first(), total: 300);
      final late = server.held = Completer<Result<PlaybackEntity>>();
      await tester.drag(scrollable(), const Offset(0, -20000));
      await tester.pump();
      expect(server.asked, [(2, 'asc')]);

      await tester.drag(scrollable(), const Offset(0, 40000));
      await tester.pump();
      await tester.tap(find.text('201–300'));
      await tester.pump();
      await tester.pump();
      late.complete(server.answer(2, 'asc'));
      await tester.pumpAndSettle();
      expect(find.text('Title 201'), findsOneWidget);

      await tester.drag(scrollable(), const Offset(0, -40000));
      await tester.pumpAndSettle();
      expect(find.text('Title 300'), findsOneWidget);
      expect(find.text('Title 200'), findsNothing);
    });

    testWidgets('a jump that fails says so at the top and tries it again', (
      tester,
    ) async {
      await open(tester, first(), total: 300);
      server.down = true;
      await tapText(tester, '201–300');
      expect(find.text('offline'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('offline')).dy,
        lessThan(tester.getTopLeft(find.text('Title 1')).dy),
      );

      server.down = false;
      await tapText(tester, 'general.retry');
      expect(find.text('offline'), findsNothing);
      expect(find.text('Title 201'), findsOneWidget);
      expect(server.asked, [(3, 'asc'), (3, 'asc')]);
    });
  });
}
