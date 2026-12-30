import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/trailer/trailer_query.dart';
import 'package:soplay/core/trailer/trailer_service.dart';
import 'package:soplay/core/widgets/poster_hero.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_hero.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _Settings implements HiveService {
  @override
  bool get heroTrailerAutoplay => true;
  @override
  final heroTrailerAutoplayChanged = ValueNotifier<bool>(true);
  @override
  dynamic noSuchMethod(Invocation i) => i.isGetter ? false : null;
}

class _Trailers implements TrailerService {
  @override
  Future<TrailerResult?> resolveFor(TrailerQuery query) async =>
      const TrailerResult(
        videoId: 'v',
        author: 'a',
        duration: Duration.zero,
        title: 't',
        streamUrl: 'https://example.test/trailer.mp4',
        thumbnail: '',
      );
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Video extends VideoPlayerPlatform {
  final volumes = <double>[];
  bool? mixes;
  int released = 0;

  @override
  Future<void> init() async {}
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async =>
      mixes = mixWithOthers;
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => 1;
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(minutes: 1),
      size: const Size(1280, 720),
    ),
  );
  @override
  Future<void> play(int playerId) async {}
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> dispose(int playerId) async => released++;
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async =>
      volumes.add(volume);
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(key: Key('picture'), color: Colors.green);
}

void main() {
  late _Video video;

  setUp(() {
    video = _Video();
    VideoPlayerPlatform.instance = video;
    getIt
      ..registerSingleton<HiveService>(_Settings())
      ..registerSingleton<TrailerService>(_Trailers());
  });
  tearDown(() async => getIt.reset());

  void phone(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// In the app bar it stands in on the page, so a tap goes the same way.
  Widget page({
    String title = 'Fixture',
    String? thumbnail,
    String? preview,
    String? banner,
    bool active = true,
    bool trailer = false,
  }) => MaterialApp(
    home: Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 440,
            pinned: true,
            flexibleSpace: FlexibleSpaceBar(
              background: DetailHeroBackground(
                thumbnail: thumbnail,
                preview: preview,
                banner: banner,
                title: title,
                trailerActive: active,
                trailerQuery: trailer
                    ? const TrailerQuery(
                        title: 'Fixture',
                        year: null,
                        isSerial: false,
                      )
                    : null,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  double shown(WidgetTester tester) => tester
      .widget<FadeTransition>(
        find
            .ancestor(
              of: find.byKey(const Key('picture')),
              matching: find.byType(FadeTransition),
            )
            .first,
      )
      .opacity
      .value;

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(page(trailer: true));
    await tester.pump(const Duration(milliseconds: 2300));
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
  }

  testWidgets('a trailer fades in, and its sound can be turned on', (
    tester,
  ) async {
    phone(tester, const Size(390, 844));
    await start(tester);
    expect(shown(tester), lessThan(0.2));
    await tester.pump(const Duration(milliseconds: 500));
    expect(shown(tester), 1);
    // Muted, it leaves the viewer's own music playing.
    expect(video.mixes, isTrue);

    final mute = find.byIcon(Icons.volume_off_rounded);
    expect(mute.hitTestable(), findsOneWidget);
    video.volumes.clear();
    await tester.tap(mute);
    await tester.pump();
    expect(video.volumes, [1.0]);
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('scrolled away it fades out, then lets the player go', (
    tester,
  ) async {
    phone(tester, const Size(390, 844));
    await start(tester);
    await tester.pump(const Duration(milliseconds: 500));

    await tester.pumpWidget(page(trailer: true, active: false));
    await tester.pump(const Duration(milliseconds: 200));
    expect(shown(tester), inExclusiveRange(0, 1));
    expect(video.released, 0);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byKey(const Key('picture')), findsNothing);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(video.released, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('coming back mid-fade keeps the same trailer', (tester) async {
    phone(tester, const Size(390, 844));
    await start(tester);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpWidget(page(trailer: true, active: false));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpWidget(page(trailer: true));
    await tester.pump(const Duration(seconds: 1));
    expect(shown(tester), 1);
    expect(video.released, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a title without a poster keeps the one it was opened from', (
    tester,
  ) async {
    phone(tester, const Size(390, 844));
    const opened = 'https://example.test/opened.jpg';
    for (final none in [null, '']) {
      await tester.pumpWidget(page(thumbnail: none, preview: opened));
      expect(
        tester
            .widget<CachedNetworkImage>(find.byType(CachedNetworkImage))
            .imageUrl,
        opened,
      );
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a wide header shows the wide still, a phone the poster', (
    tester,
  ) async {
    const banner = 'https://example.test/wide.jpg';
    Future<List<String>> pictures(Size size) async {
      phone(tester, size);
      await tester.pumpWidget(
        page(thumbnail: 'https://example.test/poster.jpg', banner: banner),
      );
      return [
        for (final image in tester.widgetList<CachedNetworkImage>(
          find.byType(CachedNetworkImage),
        ))
          image.imageUrl,
      ];
    }

    expect(await pictures(const Size(390, 844)), isNot(contains(banner)));
    // The poster stays under it, for a still that does not load.
    expect(await pictures(const Size(1194, 834)), [
      'https://example.test/poster.jpg',
      banner,
    ]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a long title is shown whole', (tester) async {
    phone(tester, const Size(390, 844));
    const long = 'The Fixture Movie: A Rather Long Second Subtitle';
    await tester.pumpWidget(page(title: long));
    expect(
      tester.renderObject<RenderParagraph>(find.text(long)).didExceedMaxLines,
      isFalse,
    );
  });

  testWidgets('the header leaves room for Play', (tester) async {
    Future<double> height(Size size, {bool poster = true}) async {
      late double result;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(size: size),
          child: Builder(
            builder: (context) {
              result = detailHeroHeight(context, poster: poster);
              return const SizedBox();
            },
          ),
        ),
      );
      return result;
    }

    expect(await height(const Size(390, 844)), 440);
    expect(await height(const Size(844, 390)), lessThan(260));
    expect(await height(const Size(390, 844), poster: false), 200);
  });
}
