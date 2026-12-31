import 'dart:convert';
import 'dart:io';

// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/analytics/analytics.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/player/player_engine.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/anilist/data/anilist_tracker.dart';
import 'package:soplay/features/app_lock/presentation/app_lock_gate.dart';
import 'package:soplay/features/detail/domain/entities/player_args.dart';
import 'package:soplay/features/detail/domain/entities/video_source_entity.dart';
import 'package:soplay/features/detail/domain/usecases/resolve_media_usecase.dart';
import 'package:soplay/features/detail/presentation/pages/player_page.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/data/history_sync_service.dart';
import 'package:soplay/features/mal/data/mal_tracker.dart';
import 'package:soplay/features/trakt/data/trakt_tracker.dart';
import 'package:soplay/features/watch_party/data/watch_party_service.dart';
import 'package:soplay/features/watch_party/domain/entities/party_state.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _Resolve implements ResolveMediaUseCase {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _History implements HistoryService {
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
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
  _Video(this.log);

  final List<String> log;
  Duration position = Duration.zero;
  bool broken = false;

  @override
  Future<void> init() async {}
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    log.add('open');
    return 1;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => broken
      ? Stream.error(PlatformException(code: 'x', message: 'no such film'))
      : Stream.value(
          VideoEvent(
            eventType: VideoEventType.initialized,
            duration: const Duration(hours: 1, minutes: 48),
            size: const Size(1920, 1080),
          ),
        );
  @override
  Future<void> play(int playerId) async => log.add('play');
  @override
  Future<void> pause(int playerId) async => log.add('pause');
  @override
  Future<void> dispose(int playerId) async {}
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async =>
      log.add('volume ${volume.toStringAsFixed(2)}');
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async =>
      log.add('speed $speed');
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

/// The whole player page as a computer shows it, over a video that plays
/// nothing.
void main() {
  const middle = Offset(560, 330);
  final log = <String>[];
  late _Video video;
  late Directory dir;
  var pointers = 100;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    markMediaKitUnavailable();
    dir = await Directory.systemTemp.createTemp('desktop_player');
    Hive.init(dir.path);
    await Hive.openBox<dynamic>(AppConstants.authBox);
    await Hive.openBox<dynamic>(AppConstants.settingsBox);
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
    log.clear();
    video = _Video(log);
    VideoPlayerPlatform.instance = video;
    getIt
      ..registerSingleton<HiveService>(HiveService())
      ..registerSingleton<ResolveMediaUseCase>(_Resolve())
      ..registerSingleton<HistoryService>(_History())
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
  Future<void> settle(WidgetTester tester, {int turns = 25}) async {
    for (var i = 0; i < turns; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 4)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> play(
    WidgetTester tester, {
    String film = 'one',
    Duration resume = Duration.zero,
  }) async {
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    void answer(String channel, Object? Function(MethodCall call) reply) =>
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          MethodChannel(channel),
          (call) async => reply(call),
        );
    answer('plugins.flutter.io/path_provider', (_) => dir.path);
    answer('dev.fluttercommunity.plus/connectivity', (_) => ['wifi']);
    answer('window_manager', (call) {
      if (call.method == 'setFullScreen') {
        log.add('full ${(call.arguments as Map)['isFullScreen']}');
      }
      return call.method.startsWith('is') ? false : null;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          key: ValueKey(film),
          args: PlayerArgs(
            title: 'Film $film',
            provider: 'sample',
            contentUrl: 'https://example.com/$film',
            headers: const {},
            resumePosition: resume,
            videoSources: [
              VideoSourceEntity(
                quality: '1080p',
                videoUrl: 'https://example.com/$film.mp4',
                isDefault: true,
                accessible: true,
              ),
            ],
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester, turns: 10);
    await tester.pump(const Duration(seconds: 12));
  }

  Future<void> click(
    WidgetTester tester, [
    Offset at = middle,
    int buttons = kPrimaryButton,
  ]) async {
    final g = await tester.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
      pointer: ++pointers,
      buttons: buttons,
    );
    await g.up();
  }

  /// How many widgets [body] rebuilt, and how often the page itself.
  Future<({int all, int page})> rebuilt(Future<void> Function() body) async {
    var all = 0, page = 0;
    debugOnRebuildDirtyWidget = (e, _) {
      all++;
      if (e.widget is PlayerPage) page++;
    };
    try {
      await body();
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    return (all: all, page: page);
  }

  testWidgets('a click pauses; a double click is full screen and no pause', (
    tester,
  ) async {
    await play(tester);
    log.clear();
    await click(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(log, ['pause']);

    // The click clock is real time.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    log.clear();
    await click(tester);
    await tester.pump(const Duration(milliseconds: 100));
    await click(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(log, ['full true']);
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pump();
    expect(log.last, 'full false');
    await leave(tester);
  });

  testWidgets('the mouse reaches the buttons of a film that did not open', (
    tester,
  ) async {
    video.broken = true;
    await play(tester);
    await settle(tester, turns: 200);
    final again = find.text('Try again');
    expect(again, findsOneWidget);
    // A moving mouse brings the controls up, over the card.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(40, 40));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(again));
    await settle(tester);
    log.clear();
    await click(tester, tester.getCenter(again));
    await settle(tester);
    expect(log, contains('open'));
    await leave(tester);
  });

  testWidgets('K pauses with a Russian layout on', (tester) async {
    await play(tester);
    log.clear();
    for (
      FocusNode? n = FocusManager.instance.primaryFocus;
      n != null;
      n = n.parent
    ) {
      final result = n.onKeyEvent?.call(
        n,
        KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.keyK,
          logicalKey: LogicalKeyboardKey('л'.codeUnitAt(0)),
          character: 'л',
          timeStamp: Duration.zero,
        ),
      );
      if (result == KeyEventResult.handled) break;
    }
    await tester.pump();
    expect(log, ['pause']);
    await leave(tester);
  });

  testWidgets('the wheel lowers the volume, and it is saved once', (
    tester,
  ) async {
    await play(tester);
    log.clear();
    final box = Hive.box<dynamic>(AppConstants.settingsBox);
    var writes = 0;
    final sub = box
        .watch(key: AppConstants.desktopVolumeKey)
        .listen((_) => writes++);
    final wheel = TestPointer(9, PointerDeviceKind.mouse)..hover(middle);
    for (var i = 0; i < 4; i++) {
      await tester.sendEventToBinding(wheel.scroll(const Offset(0, 100)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(log.last, 'volume 0.80');
    await tester.pump(const Duration(seconds: 1));
    await settle(tester, turns: 3);
    expect(writes, 1);
    await tester.runAsync(sub.cancel);
    await leave(tester);
  });

  testWidgets('Esc closes the menu, not the film', (tester) async {
    await play(tester);
    await click(tester, middle, kSecondaryButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Always on top'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Always on top'), findsNothing);
    expect(find.byType(PlayerPage), findsOneWidget);
    expect(tester.takeException(), isNull);
    await leave(tester);
  });

  testWidgets('a film opened in the middle says so, and can start over', (
    tester,
  ) async {
    await play(tester, resume: const Duration(minutes: 42, seconds: 10));
    expect(find.text('Continuing from 42:10'), findsOneWidget);
    log.clear();
    await click(tester, tester.getCenter(find.text('Start over')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(log, contains('seek 0'));
    await leave(tester);
  });

  testWidgets('a tick rebuilds one widget, a mouse move none, the page never', (
    tester,
  ) async {
    await play(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 400));
    final ticks = await rebuilt(() async {
      for (var i = 0; i < 100; i++) {
        video.position += const Duration(milliseconds: 100);
        await tester.pump(const Duration(milliseconds: 100));
      }
    });
    expect(ticks.page, 0);
    expect(ticks.all, lessThanOrEqualTo(110));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: middle);
    await mouse.moveTo(middle + const Offset(20, 20));
    await tester.pump(const Duration(milliseconds: 400));
    final moves = await rebuilt(() async {
      for (var i = 0; i < 200; i++) {
        await mouse.moveTo(middle + Offset((i % 50) * 3.0, i % 7));
        await tester.pump(const Duration(milliseconds: 1));
      }
    });
    expect(moves.page, 0);
    expect(moves.all, lessThan(60));
    await leave(tester);
  });

  // Last: it leaves the speed changed.
  testWidgets('the speed goes on to the next film', (tester) async {
    await play(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
    await tester.pump();
    final chosen = log.lastWhere((e) => e.startsWith('speed'));
    expect(chosen, isNot('speed 1.0'));
    await leave(tester);
    log.clear();
    await play(tester, film: 'two');
    expect(log, contains(chosen));
    await leave(tester);
  });
}
