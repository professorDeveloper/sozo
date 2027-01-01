import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/analytics/analytics.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/network/external_dio.dart';
import 'package:soplay/core/player/player_engine.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/features/anilist/data/anilist_tracker.dart';
import 'package:soplay/features/app_lock/presentation/app_lock_gate.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/entities/media_resolve_entity.dart';
import 'package:soplay/features/detail/domain/entities/player_args.dart';
import 'package:soplay/features/detail/domain/playback/channel_retries.dart';
import 'package:soplay/features/detail/domain/services/source_failover.dart';
import 'package:soplay/features/detail/domain/usecases/resolve_media_usecase.dart';
import 'package:soplay/features/detail/presentation/pages/player_page.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/data/history_sync_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/mal/data/mal_tracker.dart';
import 'package:soplay/features/trakt/data/trakt_tracker.dart';
import 'package:soplay/features/watch_party/data/watch_party_service.dart';
import 'package:soplay/features/watch_party/domain/entities/party_state.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

const _series = 'https://example.com/series';
const _long = Duration(minutes: 45);

class _Resolve implements ResolveMediaUseCase {
  final List<String> asked = [];
  bool live = false;

  @override
  Future<Result<MediaResolveEntity>> call({
    required String ref,
    required String provider,
    String? lang,
  }) async {
    asked.add(ref);
    return Success(
      MediaResolveEntity(
        videoUrl: 'https://example.com/$ref-${asked.length}.mp4',
        type: 'progressive',
        headers: const {},
        live: live,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Sync implements HistorySyncService {
  @override
  dynamic noSuchMethod(Invocation i) => Future<bool>.value(true);
}

class _Trakt implements TraktTracker {
  @override
  bool get isConnected => false;
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Anilist implements AnilistTracker {
  @override
  bool get isConnected => false;
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Mal implements MalTracker {
  @override
  bool get isConnected => false;
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Analytics implements Analytics {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Gate extends ChangeNotifier implements AppLockGate {
  @override
  bool get isLocked => false;
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Party implements WatchPartyService {
  @override
  final ValueNotifier<PartyState> state = ValueNotifier(PartyState.empty);
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Video extends VideoPlayerPlatform {
  final List<String> log = [];
  Duration position = Duration.zero;
  bool broken = false;
  StreamController<VideoEvent>? _events;

  void fail() => _events!.addError(
    PlatformException(code: 'x', message: 'Source error: 404'),
  );

  @override
  Future<void> init() async {}
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    log.add('open ${options.dataSource.uri}');
    position = Duration.zero;
    return 1;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    final events = _events = StreamController<VideoEvent>();
    if (broken) {
      fail();
    } else {
      events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: _long,
          size: const Size(1920, 1080),
        ),
      );
    }
    return events.stream;
  }

  @override
  Future<void> play(int playerId) async => log.add('play');
  @override
  Future<void> pause(int playerId) async => log.add('pause');
  @override
  Future<void> dispose(int playerId) async {}
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> seekTo(int playerId, Duration at) async {
    log.add('seek ${at.inSeconds}');
    position = at;
  }

  @override
  Future<Duration> getPosition(int playerId) async => position;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(color: Colors.blueGrey);
}

/// Everything the subtitle services ask for, app and outside alike.
class _Web implements HttpClientAdapter {
  final List<String> searched = [];
  final List<String> published = [];
  int slices = 0;

  /// Holds the answer to each slice of a translation back.
  Completer<void>? gate;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    final asked = options.queryParameters;
    final Object? answer;
    if (path.startsWith('/catalog/')) {
      answer = {
        'metas': [
          {'id': 'tt0000001'},
        ],
      };
    } else if (path.endsWith('/translate/lines')) {
      slices++;
      await gate?.future;
      answer = {'lines': (options.data as Map)['lines']};
    } else if (path.endsWith('/ready')) {
      if (options.method == 'POST') {
        final data = options.data as Map;
        published.add('S${data['season']}E${data['episode']}');
      }
      answer = {'items': <Object>[]};
    } else if (path.endsWith('/contents/subtitles')) {
      searched.add('S${asked['season']}E${asked['episode']}');
      answer = {
        'items': [
          {'url': 'https://example.com/made-up.srt', 'language': 'en'},
        ],
      };
    } else if (path.endsWith('.srt')) {
      final lines = StringBuffer();
      for (var i = 0; i < 300; i++) {
        final at =
            '00:${'${i ~/ 60}'.padLeft(2, '0')}:${'${i % 60}'.padLeft(2, '0')}';
        lines.write('${i + 1}\n$at,000 --> $at,900\nLine $i\n\n');
      }
      return ResponseBody.fromString('$lines', 200);
    } else {
      answer = <String, Object>{};
    }
    return ResponseBody.fromString(
      jsonEncode(answer),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// The whole player page over a video that plays nothing, and the real history.
void main() {
  late _Video video;
  late _Resolve resolve;
  late HistoryService history;
  late Directory dir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    markMediaKitUnavailable();
    dir = await Directory.systemTemp.createTemp('player_page');
    Hive.init(dir.path);
    await Hive.openBox<dynamic>(AppConstants.authBox);
    await Hive.openBox<dynamic>(AppConstants.settingsBox);
    await Hive.openBox<dynamic>(AppConstants.historyBox);
    Localization.load(
      const Locale('en'),
      translations: Translations(
        jsonDecode(File('assets/translations/en.json').readAsStringSync())
            as Map<String, dynamic>,
      ),
    );
  });

  tearDownAll(() async {
    resetMediaKitAvailability();
    dir.deleteSync(recursive: true);
  });

  setUp(() {
    video = _Video();
    resolve = _Resolve();
    history = HistoryService();
    VideoPlayerPlatform.instance = video;
    getIt
      ..registerSingleton<HiveService>(HiveService())
      ..registerSingleton<ResolveMediaUseCase>(resolve)
      ..registerSingleton<HistoryService>(history)
      ..registerSingleton<HistorySyncService>(_Sync())
      ..registerSingleton<TraktTracker>(_Trakt())
      ..registerSingleton<AnilistTracker>(_Anilist())
      ..registerSingleton<MalTracker>(_Mal())
      ..registerSingleton<Analytics>(_Analytics())
      ..registerSingleton<AppLockGate>(_Gate())
      ..registerSingleton<WatchPartyService>(_Party());
  });
  tearDown(() => getIt.reset());

  /// Real time and test time in turns: the boxes and the page need the first.
  Future<void> settle(WidgetTester tester, {int turns = 40}) async {
    for (var i = 0; i < turns; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 4)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Long enough to count as a viewing, which is told by a real clock.
  Future<void> watchFor(WidgetTester tester, Duration how) async {
    await tester.runAsync(() => Future<void>.delayed(how));
    await settle(tester, turns: 5);
  }

  Future<void> open(
    WidgetTester tester,
    PlayerArgs args, {
    Size size = const Size(1366, 768),
    VoidCallback? meanwhile,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    void answer(String channel, Object? Function(MethodCall call) reply) =>
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          MethodChannel(channel),
          (call) async => reply(call),
        );
    answer('plugins.flutter.io/path_provider', (_) => dir.path);
    answer('dev.fluttercommunity.plus/connectivity', (_) => ['wifi']);
    answer('dev.fluttercommunity.plus/connectivity_status', (_) => null);
    answer(
      'window_manager',
      (call) => call.method.startsWith('is') ? false : null,
    );
    await tester.pumpWidget(MaterialApp(home: PlayerPage(args: args)));
    meanwhile?.call();
    await settle(tester);
  }

  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester, turns: 10);
    await tester.pump(const Duration(seconds: 12));
  }

  Duration? place(int episode) {
    final row = history.get(_series, episodeNumber: episode);
    return row == null ? null : Duration(milliseconds: row.positionMs);
  }

  testWidgets(
    'a place in an episode outlives everything that is not watching',
    (tester) async {
      const half = Duration(minutes: 20);
      await tester.runAsync(
        () => history.save(
          HistoryItem(
            contentUrl: _series,
            provider: 'sample',
            title: 'Made-up series',
            isSerial: true,
            episodeIndex: 1,
            episodeNumber: 2,
            episodeLabel: 'Two',
            positionMs: half.inMilliseconds,
            durationMs: _long.inMilliseconds,
            watchedAt: 1,
          ),
        ),
      );
      await open(
        tester,
        const PlayerArgs(
          title: 'Made-up series',
          provider: 'sample',
          contentUrl: _series,
          headers: {},
          totalEpisodes: 3,
          episodes: [
            EpisodeEntity(episode: 1, label: 'One', mediaRef: 'one'),
            EpisodeEntity(episode: 2, label: 'Two', mediaRef: 'two'),
            EpisodeEntity(episode: 3, label: 'Three', mediaRef: 'three'),
          ],
        ),
      );
      expect(video.log, contains('play'));
      const five = Duration(minutes: 5);
      video.position = five;
      await watchFor(tester, const Duration(milliseconds: 10300));

      // On to one that was half watched another day.
      video.log.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.pump();
      expect(place(1), five, reason: 'the one that was left');
      expect(place(2), half, reason: 'nothing of it has played yet');
      await settle(tester);
      expect(video.log, contains('seek ${half.inSeconds}'));
      expect(find.text('Continuing from 20:00'), findsOneWidget);

      // The link dies for good.
      SourceFailover.instance.decline('Made-up series', 2);
      const further = Duration(minutes: 25);
      video.position = further;
      await settle(tester, turns: 10);
      video.log.clear();
      video.broken = true;
      video.fail();
      await settle(tester, turns: 400);
      expect(find.text('Try again'), findsOneWidget);
      expect(place(2), further);

      // And Try again goes on from there, not from the top.
      video.broken = false;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(video.log.last, 'play');
      expect(video.log, contains('seek ${further.inSeconds}'));

      await leave(tester);
      expect(place(2), further);
      expect(place(1), five);
      expect(place(3), isNull);
    },
  );

  testWidgets('a channel that never shows a picture is given up on', (
    tester,
  ) async {
    video.broken = true;
    resolve.live = true;
    await open(
      tester,
      const PlayerArgs(
        title: 'Made-up channel',
        provider: 'sample',
        contentUrl: 'https://example.com/channel',
        headers: {},
        movieUrl: 'https://example.com/channel-old.mp4',
        mediaRef: 'channel',
        live: true,
      ),
    );
    expect(find.text('Try again'), findsNothing, reason: 'it may come back');
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(seconds: 1));
      await settle(tester, turns: 2);
    }
    final opens = video.log.where((l) => l.startsWith('open')).toList();
    expect(opens, hasLength(1 + ChannelRetries.silentOpens));
    expect(opens[1], contains('channel-old'));
    expect(opens[2], contains('channel-1'), reason: 'a new link by then');
    expect(find.text('Try again'), findsOneWidget);

    video.broken = false;
    video.log.clear();
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(video.log.first, contains('channel-4'));
    expect(video.log, contains('play'));
    expect(find.text('Try again'), findsNothing);
    await leave(tester);
  });

  testWidgets('a channel that drops comes back the way it was left', (
    tester,
  ) async {
    resolve.live = true;
    await open(
      tester,
      const PlayerArgs(
        title: 'Made-up channel',
        provider: 'sample',
        contentUrl: 'https://example.com/channel',
        headers: {},
        movieUrl: 'https://example.com/channel-old.mp4',
        mediaRef: 'channel',
        live: true,
      ),
    );
    Future<void> drop() async {
      video.log.clear();
      video.fail();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(seconds: 1));
        await settle(tester, turns: 2);
      }
      expect(video.log.first, startsWith('open'));
    }

    await drop();
    expect(video.log, contains('play'), reason: 'it was playing');

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle(tester, turns: 5);
    expect(video.log.last, 'pause');
    await drop();
    expect(video.log, isNot(contains('play')), reason: 'it was paused');
    await drop();
    expect(video.log, isNot(contains('play')), reason: 'nor the next time');

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle(tester, turns: 5);
    expect(video.log.last, 'play');
    await drop();
    expect(video.log, contains('play'));
    await leave(tester);
  });

  testWidgets('a translation stays with the episode it was made for', (
    tester,
  ) async {
    final web = _Web()..gate = Completer<void>();
    final outside = ExternalDio.instance.httpClientAdapter;
    ExternalDio.instance.httpClientAdapter = web;
    addTearDown(() => ExternalDio.instance.httpClientAdapter = outside);
    getIt.registerSingleton<Dio>(
      Dio(BaseOptions(baseUrl: 'https://example.com'))..httpClientAdapter = web,
    );
    final hive = getIt<HiveService>();
    // Not awaited: the box may still be busy with a write of the test before,
    // whose clock has stopped. It reads back at once all the same.
    unawaited(hive.setSubtitleAutoTranslate(true));
    unawaited(hive.setSubtitleTranslateLang('uz'));
    await open(
      tester,
      const PlayerArgs(
        title: 'Made-up series',
        provider: 'sample',
        contentUrl: 'https://www.themoviedb.org/tv/1',
        headers: {},
        totalEpisodes: 2,
        episodes: [
          EpisodeEntity(
            episode: 11,
            label: 'One',
            mediaRef: 'two-one',
            season: 2,
            numberInSeason: 1,
          ),
          EpisodeEntity(
            episode: 12,
            label: 'Two',
            mediaRef: 'two-two',
            season: 2,
            numberInSeason: 2,
          ),
        ],
      ),
    );
    expect(web.searched, ['S2E1']);
    expect(web.slices, 1);

    // On to the next one with the first slice still out.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.pump();
    web.gate!.complete();
    web.gate = null;
    await settle(tester, turns: 80);
    expect(web.searched, ['S2E1', 'S2E2']);
    expect(web.slices, 1 + 3, reason: 'the first one is asked no further');
    expect(web.published, ['S2E2']);

    unawaited(hive.setSubtitleAutoTranslate(false));
    await leave(tester);
  });

  testWidgets('a film that opens in a pocket waits for the phone to be back', (
    tester,
  ) async {
    debugPhoneLayout = true;
    addTearDown(() => debugPhoneLayout = false);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    await open(
      tester,
      const PlayerArgs(
        title: 'Made-up film',
        provider: 'sample',
        contentUrl: 'https://example.com/film',
        headers: {},
        movieUrl: 'https://example.com/film.mp4',
      ),
      size: const Size(844, 390),
      meanwhile: () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.paused,
      ),
    );
    expect(video.log, contains('open https://example.com/film.mp4'));
    expect(video.log, isNot(contains('play')));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester, turns: 5);
    expect(video.log, contains('play'));
    await leave(tester);
  });
}
