// The rows of the episode list, what a long press on one offers, the batch
// download, and what the list remembers.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/widgets/app_chip.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/features/comments/domain/episode_key.dart';
import 'package:soplay/features/comments/domain/repositories/comments_repository.dart';
import 'package:soplay/features/comments/domain/repositories/episode_comments_repository.dart';
import 'package:soplay/features/detail/data/title_prefs_store.dart';
import 'package:soplay/features/detail/data/watched_episodes.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/entities/episodes_args.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/detail/presentation/pages/episodes_page.dart';
import 'package:soplay/features/download/data/download_batch_queue.dart';
import 'package:soplay/features/download/domain/entities/download_request.dart';
import 'package:soplay/features/download/domain/repositories/download_repository.dart';
import 'package:soplay/features/download/domain/repositories/offline_title_repository.dart';
import 'package:soplay/features/download/domain/usecases/download_request_builder.dart';
import 'package:soplay/features/download/domain/usecases/enqueue_download_usecase.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';
import 'package:soplay/features/history/data/history_service.dart';

import '../download/offline_fakes.dart';

const _url = 'https://old.test/show';

class _Builder implements DownloadRequestBuilder {
  final List<int> asked = [];
  final Set<int> broken = {};
  Completer<void>? held;

  @override
  Future<DownloadBuild> quietVideo(DownloadTitle title, EpisodeEntity e) async {
    asked.add(e.episode);
    await held?.future;
    if (broken.contains(e.episode)) {
      return const DownloadBuild.failed(DownloadBuildFailure.resolveFailed);
    }
    return DownloadBuild.ready(
      DownloadRequest.video(
        contentUrl: title.contentUrl,
        provider: title.provider,
        title: title.title,
        sourceUrl: 'https://cdn.test/${e.episode}.mp4',
        episodeNumber: e.episode,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Enqueue implements EnqueueDownloadUseCase {
  @override
  Future<EnqueueOutcome> call(DownloadRequest request) async =>
      EnqueueOutcome.started;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Server implements GetEpisodesUseCase {
  final List<(int, String)> asked = [];

  @override
  Future<Result<PlaybackEntity>> call(
    String contentUrl, {
    int page = 1,
    int size = 100,
    String sort = 'asc',
    String? provider,
    bool fresh = false,
  }) async {
    asked.add((page, sort));
    return Success(
      PlaybackEntity(
        provider: 'src',
        contentUrl: _url,
        isSerial: true,
        episodes: [
          for (var i = (page - 1) * 100; i < page * 100; i++)
            _ep(sort == 'desc' ? 300 - i : i + 1),
        ],
        videoSources: const [],
        playerSrc: null,
        headers: const {},
        page: page,
        total: 300,
        totalPages: 3,
        sort: sort,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Comments implements CommentsRepository, EpisodeCommentsRepository {
  @override
  Future<Result<Map<String, int>>> episodeCounts({
    required String provider,
    required String contentUrl,
  }) async => Success({EpisodeKey.of(isSerial: true, episodeNumber: 1)!: 7});
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

EpisodeEntity _ep(
  int n, {
  String? label,
  int? season,
  int? inSeason,
  String? image,
  String? overview,
  String? airdate,
  bool dubbed = false,
}) => EpisodeEntity(
  episode: n,
  label: label ?? 'Title $n',
  mediaRef: '$n',
  season: season,
  numberInSeason: inSeason,
  image: image,
  overview: overview,
  airdate: airdate,
  hasSub: dubbed,
  hasDub: dubbed,
);

void main() {
  late HistoryService history;
  late WatchedEpisodes watched;
  late _Server server;
  late _Builder builder;
  late MemoryTitles titles;

  setUp(() async {
    await getIt.reset();
    await Hive.openBox(AppConstants.historyBox, bytes: Uint8List(0));
    await Hive.openBox(AppConstants.settingsBox, bytes: Uint8List(0));
    history = HistoryService();
    watched = WatchedEpisodes(history: history, report: (_, _) async {});
    server = _Server();
    builder = _Builder();
    titles = MemoryTitles();
    final downloads = GetDownloadsUseCase(MemoryDownloads());
    getIt
      ..registerSingleton<HistoryService>(history)
      ..registerSingleton<WatchedEpisodes>(watched)
      ..registerSingleton<GetDownloadsUseCase>(downloads)
      ..registerSingleton<EnqueueDownloadUseCase>(_Enqueue())
      ..registerSingleton<DownloadRequestBuilder>(builder)
      ..registerSingleton<DownloadBatchQueue>(
        DownloadBatchQueue(
          builder: builder,
          enqueue: _Enqueue(),
          downloads: downloads,
        ),
      )
      ..registerSingleton<OfflineTitleRepository>(titles)
      ..registerSingleton<GetEpisodesUseCase>(server);
  });

  tearDown(() async {
    debugSetTvPlatform(false);
    await getIt.reset();
    await Hive.close();
  });

  Future<void> open(
    WidgetTester tester,
    List<EpisodeEntity> episodes, {
    String provider = 'src',
    int? total,
    int? focus,
    Size size = const Size(800, 1600),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => EpisodesPage(
                    args: EpisodesArgs(
                      title: 'Show',
                      contentUrl: _url,
                      provider: provider,
                      episodes: episodes,
                      total: total ?? episodes.length,
                      totalPages: ((total ?? 1) / 100).ceil(),
                      focusEpisode: focus,
                    ),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> hold(WidgetTester tester, String text) async {
    await tester.longPress(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> select(WidgetTester tester, List<int> numbers) async {
    await hold(tester, 'Title ${numbers.first}');
    await tapText(tester, 'episodes.select_several');
    for (final n in numbers.skip(1)) {
      await tapText(tester, 'Title $n');
    }
  }

  group('downloading several', () {
    testWidgets('keeps to the ones picked when the list is turned round', (
      tester,
    ) async {
      await open(tester, [for (var n = 1; n <= 8; n++) _ep(n)]);
      await select(tester, [1, 2, 3]);
      final hold = builder.held = Completer<void>();
      await tester.tap(find.text('detail.download_n'));
      await tester.pump();
      expect(find.text('detail.download_queueing_n'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pump(const Duration(milliseconds: 400));
      hold.complete();
      await tester.pumpAndSettle();
      expect(builder.asked, [1, 2, 3]);
      expect(find.text('detail.download_queueing_n'), findsNothing);
      expect(find.text('detail.download_queued_n'), findsOneWidget);
    });

    testWidgets('goes on when the page is left, and says what failed', (
      tester,
    ) async {
      builder.broken.add(2);
      await open(tester, [for (var n = 1; n <= 8; n++) _ep(n)]);
      await select(tester, [1, 2, 3]);
      final hold = builder.held = Completer<void>();
      await tester.tap(find.text('detail.download_n'));
      await tester.pump();
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(EpisodesPage), findsNothing);

      hold.complete();
      await tester.pumpAndSettle();
      expect(builder.asked, [1, 2, 3]);
      expect(
        find.text('Show · detail.download_queued_n · detail.download_failed_n'),
        findsOneWidget,
      );
    });

    testWidgets('can be stopped', (tester) async {
      await open(tester, [for (var n = 1; n <= 8; n++) _ep(n)]);
      await select(tester, [1, 2, 3]);
      final hold = builder.held = Completer<void>();
      await tester.tap(find.text('detail.download_n'));
      await tester.pump();
      await tester.tap(find.text('general.cancel'));
      await tester.pump();
      expect(find.text('detail.download_queueing_n'), findsNothing);
      hold.complete();
      await tester.pumpAndSettle();
      expect(builder.asked, [1]);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('a row', () {
    testWidgets('with a picture and no name says its number', (tester) async {
      await open(tester, [
        _ep(1, label: 'Episode 1', image: 'https://i/1.jpg'),
        _ep(2, label: '', image: 'https://i/2.jpg'),
        _ep(3, label: 'Pilot', image: 'https://i/3.jpg'),
      ]);
      expect(find.text('detail.episode_n'), findsNWidgets(2));
      expect(find.text('Pilot'), findsOneWidget);
    });

    testWidgets('without a picture says when it aired', (tester) async {
      await open(tester, [_ep(1, airdate: '2026-12-30')]);
      expect(find.text('Dec 30, 2026'), findsOneWidget);
    });

    testWidgets('leaves the name its width on a small phone', (tester) async {
      getIt.registerSingleton<CommentsRepository>(_Comments());
      await open(tester, [
        _ep(
          1,
          label: 'The Beginning of the End',
          image: 'https://i/1.jpg',
          dubbed: true,
        ),
      ], size: const Size(320, 640));
      expect(tester.takeException(), isNull);
      final title = tester.getRect(find.text('The Beginning of the End'));
      expect(title.width, greaterThan(80));
      expect(
        tester.getRect(find.text('SUB')).top,
        greaterThanOrEqualTo(title.bottom),
      );
    });
  });

  testWidgets('what is tapped is at least 44 high', (tester) async {
    getIt.registerSingleton<CommentsRepository>(_Comments());
    final semantics = tester.ensureSemantics();
    await open(tester, [
      for (var n = 1; n <= 4; n++) _ep(n, season: n < 3 ? 1 : 2, inSeason: n),
    ]);
    double tapHeight(Finder inside) => tester
        .getSize(
          find.ancestor(of: inside, matching: find.byType(InkWell)).first,
        )
        .height;
    expect(tapHeight(find.text('search.sort_oldest')), 44);
    expect(tapHeight(find.text('7')), 44);
    expect(tester.getSize(find.byType(AppChip).first).height, 44);
    expect(
      find.bySemanticsLabel(RegExp('player.episode_comments')),
      findsWidgets,
    );
    semantics.dispose();
  });

  group('the long press', () {
    testWidgets('offers what the episode is about, when that is known', (
      tester,
    ) async {
      await open(tester, [
        _ep(1, overview: 'He finds the map.', airdate: '2026-12-30'),
        _ep(2),
      ]);
      expect(find.text('He finds the map.'), findsNothing);
      await hold(tester, 'Title 1');
      expect(find.text('He finds the map.'), findsNothing);
      await tapText(tester, 'movie.description');
      expect(find.text('He finds the map.'), findsOneWidget);

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await hold(tester, 'Title 2');
      expect(find.text('movie.description'), findsNothing);
    });

    testWidgets('speaks of chapters where there are chapters', (tester) async {
      await open(tester, [
        for (var n = 1; n <= 13; n++) _ep(n, label: 'Ch. $n'),
      ], provider: 'mn:1');
      expect(find.text('episodes.chapter_count'), findsOneWidget);
      expect(find.text('episodes.chapter_filter_hint'), findsOneWidget);
      await hold(tester, 'Ch. 3');
      expect(find.text('episodes.chapter_n · Ch. 3'), findsOneWidget);
      expect(find.textContaining('detail.episode'), findsNothing);
    });
  });

  group('on a television', () {
    Future<void> press(WidgetTester tester, {bool long = false}) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      if (long) await tester.pump(const Duration(milliseconds: 600));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
    }

    void focusRow(WidgetTester tester, String title) =>
        Focus.of(tester.element(find.text(title))).requestFocus();

    testWidgets('a held OK opens the menu, with what the small buttons do', (
      tester,
    ) async {
      debugSetTvPlatform(true);
      getIt.registerSingleton<CommentsRepository>(_Comments());
      await open(tester, [for (var n = 1; n <= 4; n++) _ep(n)]);
      focusRow(tester, 'Title 1');
      await tester.pumpAndSettle();
      await press(tester, long: true);
      expect(find.text('episodes.mark_watched'), findsOneWidget);
      expect(find.text('detail.download_action'), findsOneWidget);
      expect(find.text('player.episode_comments'), findsOneWidget);

      await tapText(tester, 'episodes.mark_watched');
      expect(watched.of('src', _url), {1});
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('and, while selecting, what the bar does', (tester) async {
      debugSetTvPlatform(true);
      await open(tester, [for (var n = 1; n <= 4; n++) _ep(n)]);
      focusRow(tester, 'Title 1');
      await tester.pumpAndSettle();
      await press(tester, long: true);
      await tapText(tester, 'episodes.select_several');
      focusRow(tester, 'Title 3');
      await tester.pumpAndSettle();
      await press(tester);
      await press(tester, long: true);
      await tester.tap(find.widgetWithText(ListTile, 'detail.download_n'));
      await tester.pumpAndSettle();
      expect(builder.asked, [1, 3]);
    });
  });

  group('the order', () {
    Future<void> turned() =>
        TitlePrefsStore().rememberSort('src', _url, 'desc');
    bool above(WidgetTester tester, String a, String b) =>
        tester.getTopLeft(find.text(a)).dy < tester.getTopLeft(find.text(b)).dy;

    testWidgets('is the one the title was left in', (tester) async {
      final run = [for (var n = 1; n <= 8; n++) _ep(n)];
      await open(tester, run);
      expect(above(tester, 'Title 1', 'Title 8'), isTrue);
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();
      expect(TitlePrefsStore().sortFor('src', _url), 'desc');

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await tapText(tester, 'open');
      expect(above(tester, 'Title 8', 'Title 1'), isTrue);
      expect(server.asked, isEmpty);
    });

    testWidgets('is asked of the source for a part of a run', (tester) async {
      await turned();
      await open(tester, [for (var n = 1; n <= 100; n++) _ep(n)], total: 300);
      expect(server.asked, [(1, 'desc')]);
      expect(find.text('Title 300'), findsOneWidget);
      expect(titles.notedEpisodes.single.sort, 'desc');
    });

    testWidgets('waits when the page was opened for one episode', (
      tester,
    ) async {
      await turned();
      await open(
        tester,
        [for (var n = 1; n <= 100; n++) _ep(n)],
        total: 300,
        focus: 5,
      );
      expect(server.asked, isEmpty);
      expect(find.text('Title 5'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('the season strip', () {
    List<EpisodeEntity> run() => [
      for (var n = 1; n <= 4; n++) _ep(n, season: 1, inSeason: n),
      for (var n = 5; n <= 7; n++) _ep(n, season: 2, inSeason: n - 4),
    ];
    Future<void> watch() => watched.mark(
      EpisodeRun(
        provider: 'src',
        contentUrl: _url,
        title: 'Show',
        episodes: run(),
      ),
      [1, 2],
    );

    testWidgets('says how much of a season is watched', (tester) async {
      await watch();
      await open(tester, run());
      expect(find.text('episodes.season_n · 2 / 4'), findsOneWidget);
      expect(find.text('episodes.season_n · 3'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('but not from a part of the run', (tester) async {
      await watch();
      await open(tester, run(), total: 300);
      expect(find.textContaining('2 / '), findsNothing);
      await tester.pump(const Duration(seconds: 10));
    });
  });

  testWidgets('pages opened on the list are kept for offline', (tester) async {
    await open(tester, [for (var n = 1; n <= 100; n++) _ep(n)], total: 300);
    await tapText(tester, '201–300');
    expect(
      [for (final p in titles.notedEpisodes) (p.page, p.totalPages)],
      [(3, 3)],
    );
  });
}
