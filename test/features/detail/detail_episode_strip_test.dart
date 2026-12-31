import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/detail/data/watched_episodes.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/detail/domain/entities/season_info.dart';
import 'package:soplay/features/detail/domain/repositories/detail_repository.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_episode_strip.dart';
import 'package:soplay/features/history/data/history_service.dart';

EpisodeEntity _ep(int n, {int? season, int? inSeason, String label = ''}) =>
    EpisodeEntity(
      episode: n,
      label: label,
      mediaRef: 'r$n',
      season: season,
      numberInSeason: inSeason,
    );

PlaybackEntity _run(
  List<EpisodeEntity> episodes, {
  int? total,
  int size = 100,
}) => PlaybackEntity(
  provider: 'src',
  contentUrl: 'a',
  isSerial: true,
  episodes: episodes,
  videoSources: const [],
  playerSrc: null,
  headers: const {},
  total: total ?? episodes.length,
  size: size,
);

class _Source implements DetailRepository {
  final pages = <int>[];
  final holds = <int, Completer<void>>{};

  @override
  Future<Result<PlaybackEntity>> getEpisodes(
    String contentUrl, {
    int page = 1,
    int size = 100,
    String sort = 'asc',
    String? provider,
    bool fresh = false,
  }) async {
    pages.add(page);
    await holds[page]?.future;
    return Success(
      _run(
        [for (var i = 1; i <= size; i++) _ep((page - 1) * size + i)],
        total: 1000,
        size: size,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late Directory dir;
  late _Source source;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('strip');
    Hive.init(dir.path);
  });
  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });
  setUp(() async {
    await Hive.openBox(AppConstants.historyBox);
    source = _Source();
    final history = HistoryService();
    getIt
      ..registerSingleton<HistoryService>(history)
      ..registerSingleton<GetEpisodesUseCase>(GetEpisodesUseCase(source))
      ..registerSingleton<WatchedEpisodes>(
        WatchedEpisodes(history: history, report: (_, _) async {}),
      );
  });
  tearDown(() async => getIt.reset());

  final played = <int>[];
  final all = <int?>[];

  Future<void> pump(
    WidgetTester tester,
    PlaybackEntity? playback, {
    int? current,
    List<SeasonInfo> seasons = const [],
    double textScale = 1,
    TextDirection direction = TextDirection.ltr,
    double width = 390,
  }) async {
    played.clear();
    all.clear();
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 844),
            textScaler: TextScaler.linear(textScale),
          ),
          child: Directionality(
            textDirection: direction,
            child: Scaffold(
              body: SingleChildScrollView(
                child: DetailEpisodeStrip(
                  playback: playback,
                  contentUrl: 'a',
                  provider: 'src',
                  current: () => current,
                  seasons: seasons,
                  onPlay: (e) => played.add(e.episode),
                  onSeeAll: all.add,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  final seasons = _run([
    for (var i = 1; i <= 6; i++)
      _ep(i, season: 1, inSeason: i, label: 'One $i'),
    for (var i = 1; i <= 6; i++)
      _ep(6 + i, season: 2, inSeason: i, label: 'Two $i'),
  ]);

  testWidgets('opens in the season and at the episode being watched', (
    tester,
  ) async {
    await pump(tester, seasons, current: 9);
    expect(find.text('3. Two 3'), findsOneWidget);
    expect(find.textContaining('One'), findsNothing);
    await tester.tap(find.text('3. Two 3'));
    expect(played, [9]);
    await tester.tap(find.text('general.see_all'));
    expect(all, [2]);
  });

  testWidgets('large text does not cost the season its number', (tester) async {
    await pump(tester, seasons, current: 9, textScale: 1.6, width: 320);
    expect(
      tester
          .renderObject<RenderParagraph>(find.text('episodes.season_n').first)
          .didExceedMaxLines,
      isFalse,
    );
  });

  testWidgets('another season is picked by its poster', (tester) async {
    await pump(tester, seasons, current: 9);
    await tester.tap(find.byIcon(Icons.expand_more_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('episodes.season_n').at(1));
    await tester.pumpAndSettle();
    expect(find.text('1. One 1'), findsOneWidget);
  });

  testWidgets('a long run shows the part of it being watched', (tester) async {
    await pump(
      tester,
      _run([for (var i = 1; i <= 100; i++) _ep(i)], total: 1000),
      current: 734,
    );
    await tester.pumpAndSettle();
    expect(source.pages, [8]);
    await tester.tapAt(const Offset(60, 80));
    expect(played, [734]);
  });

  PlaybackEntity long() =>
      _run([for (var i = 1; i <= 100; i++) _ep(i)], total: 1000);

  testWidgets('and goes back to the first part with the viewer', (
    tester,
  ) async {
    final run = long();
    await pump(tester, run, current: 734);
    await tester.pumpAndSettle();
    await pump(tester, run, current: 5);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(60, 80));
    expect(played, [5]);
    expect(source.pages, [8]);
  });

  testWidgets('a refresh keeps that part until its own answer is here', (
    tester,
  ) async {
    await pump(tester, long(), current: 734);
    await tester.pumpAndSettle();
    source.holds[8] = Completer();
    await pump(tester, long(), current: 734);
    expect(source.pages, [8, 8]);
    await tester.tapAt(const Offset(60, 80));
    expect(played, [734]);
    source.holds[8]!.complete();
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(60, 80));
    expect(played, [734, 734]);
  });

  testWidgets('a part that comes late does not replace a later one', (
    tester,
  ) async {
    final run = long();
    source.holds[8] = Completer();
    await pump(tester, run, current: 734);
    await pump(tester, run, current: 915);
    await tester.pumpAndSettle();
    source.holds[8]!.complete();
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(60, 80));
    expect(played, [915]);
  });

  testWidgets('nor one the viewer has come back to', (tester) async {
    final run = long();
    await pump(tester, run, current: 734);
    await tester.pumpAndSettle();
    source.holds[10] = Completer();
    await pump(tester, run, current: 915);
    await pump(tester, run, current: 734);
    source.holds[10]!.complete();
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(60, 80));
    expect(played, [734]);
  });

  testWidgets('a list that replaces another opens at its own place', (
    tester,
  ) async {
    PlaybackEntity thirty() => _run([for (var i = 1; i <= 30; i++) _ep(i)]);
    await pump(tester, thirty(), current: 20);
    await pump(tester, null, current: 3);
    await pump(tester, thirty(), current: 3);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(60, 80));
    expect(played, [3]);
  });

  testWidgets('a number is read out once', (tester) async {
    await pump(
      tester,
      _run(const [EpisodeEntity(episode: 7, label: 'Pilot', mediaRef: 'a7')]),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('7. Pilot'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    for (final direction in TextDirection.values) {
      testWidgets('fits at ${scale}x, ${direction.name}', (tester) async {
        await pump(
          tester,
          seasons,
          current: 9,
          textScale: scale,
          direction: direction,
          width: 320,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('waits without a spinner that never ends', (tester) async {
    await pump(tester, null);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('general.see_all'), findsNothing);
  });
}
