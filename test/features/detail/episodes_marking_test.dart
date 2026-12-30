// Marking from the episode list itself: the long press, the selection bar and
// Undo.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/features/detail/data/watched_episodes.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/entities/episodes_args.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/detail/presentation/pages/episodes_page.dart';
import 'package:soplay/features/download/data/download_batch_queue.dart';
import 'package:soplay/features/download/domain/entities/download_item.dart';
import 'package:soplay/features/download/domain/usecases/download_request_builder.dart';
import 'package:soplay/features/download/domain/usecases/enqueue_download_usecase.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/manga/data/chapter_read_store.dart';

class _NoDownloads implements GetDownloadsUseCase {
  @override
  final ValueNotifier<int> revision = ValueNotifier(0);
  @override
  DownloadItem? byId(String id) => null;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _NoEnqueue implements EnqueueDownloadUseCase {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _NoBuilder implements DownloadRequestBuilder {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _NoEpisodes implements GetEpisodesUseCase {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const _url = 'https://a/show';

void main() {
  late WatchedEpisodes watched;
  late HistoryService history;
  late List<List<int>> sent;

  setUp(() async {
    await getIt.reset();
    await Hive.openBox(AppConstants.historyBox, bytes: Uint8List(0));
    history = HistoryService();
    sent = [];
    watched = WatchedEpisodes(
      history: history,
      report: (_, episodes) async => sent.add(episodes),
    );
    getIt
      ..registerSingleton<HistoryService>(history)
      ..registerSingleton<WatchedEpisodes>(watched)
      ..registerSingleton<GetDownloadsUseCase>(_NoDownloads())
      ..registerSingleton<EnqueueDownloadUseCase>(_NoEnqueue())
      ..registerSingleton<DownloadRequestBuilder>(_NoBuilder())
      ..registerSingleton<DownloadBatchQueue>(
        DownloadBatchQueue(
          builder: _NoBuilder(),
          enqueue: _NoEnqueue(),
          downloads: _NoDownloads(),
        ),
      )
      ..registerSingleton<GetEpisodesUseCase>(_NoEpisodes());
  });

  tearDown(() async {
    await getIt.reset();
    await Hive.close();
  });

  Future<void> open(
    WidgetTester tester, {
    int from = 1,
    int page = 1,
    int total = 5,
    String provider = 'src',
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EpisodesPage(
          args: EpisodesArgs(
            title: 'Show',
            contentUrl: _url,
            provider: provider,
            page: page,
            total: total,
            totalPages: (total / 100).ceil(),
            episodes: [
              for (var n = from; n < from + 5; n++)
                EpisodeEntity(episode: n, label: 'Title $n', mediaRef: '$n'),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Set<int> marks() => watched.of('src', _url);
  Finder ticks() => find.byIcon(Icons.check_rounded);

  testWidgets('a long press marks this episode and all before', (tester) async {
    await open(tester);
    expect(ticks(), findsNothing);

    await tester.longPress(find.text('Title 3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('episodes.mark_watched_up_to'));
    await tester.pumpAndSettle();

    expect(marks(), {1, 2, 3});
    expect(ticks(), findsNWidgets(3));
    expect(history.get(_url)?.episodeNumber, 4);

    await tester.tap(find.text('player.undo'));
    await tester.pumpAndSettle();
    expect(marks(), isEmpty);
    expect(ticks(), findsNothing);
    expect(history.get(_url), isNull);

    await tester.pump(const Duration(seconds: 10));
    expect(sent, isEmpty);
  });

  testWidgets('a watched episode can be unmarked, and the first one has no '
      '"all before"', (tester) async {
    await watched.mark(
      const EpisodeRun(
        provider: 'src',
        contentUrl: _url,
        title: 'Show',
        episodes: [],
      ),
      [1],
    );
    await open(tester);

    await tester.longPress(find.text('Title 1'));
    await tester.pumpAndSettle();
    expect(find.text('episodes.mark_watched_up_to'), findsNothing);
    await tester.tap(find.text('episodes.mark_unwatched'));
    await tester.pumpAndSettle();

    expect(marks(), isEmpty);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a selection is marked from the bar, as one report', (
    tester,
  ) async {
    await open(tester);
    await tester.longPress(find.text('Title 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('episodes.select_several'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Title 4'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('detail.watched'));
    await tester.pumpAndSettle();

    expect(marks(), {2, 4});
    await tester.pump(const Duration(seconds: 10));
    expect(sent, [
      [2, 4],
    ]);
  });

  testWidgets('a chapter is marked read, and is never watch history', (
    tester,
  ) async {
    const manga = 'mn:src';
    await open(tester, provider: manga);
    await tester.longPress(find.text('Title 3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('episodes.mark_read_up_to'));
    await tester.pumpAndSettle();

    expect(ChapterReadStore().read(manga, _url), {1, 2, 3});
    expect(history.get(_url), isNull);
    await tester.pump(const Duration(seconds: 10));
    expect(sent, isEmpty);
  });
}
