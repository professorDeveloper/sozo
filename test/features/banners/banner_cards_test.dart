import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/banners/domain/entities/banner_item.dart';
import 'package:soplay/features/banners/domain/repositories/banners_repository.dart';
import 'package:soplay/features/banners/presentation/bloc/banners_bloc.dart';
import 'package:soplay/features/banners/presentation/widgets/banners_carousel.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/link.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _Repository implements BannersRepository {
  final seen = <String>[];
  final tapped = <String>[];

  @override
  Future<Result<List<BannerItem>>> list(String placement) async =>
      const Success([]);
  @override
  Future<void> trackView(String id) async => seen.add(id);
  @override
  Future<void> trackClick(String id) async => tapped.add(id);
}

class _Slow extends _Repository {
  Completer<Result<List<BannerItem>>> answer = Completer();

  @override
  Future<Result<List<BannerItem>>> list(String placement) => answer.future;
}

class _NoBrowser extends UrlLauncherPlatform {
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async =>
      throw StateError('no browser');
}

/// A picture that is there at once, or fails at once.
class _Picture extends ImageProvider<_Picture> {
  _Picture(this.image);

  final ui.Image? image;

  @override
  Future<_Picture> obtainKey(ImageConfiguration c) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Picture key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(
        image == null
            ? Future.error('no picture')
            : SynchronousFuture(ImageInfo(image: image!.clone())),
        informationCollector: () => const [],
      );
}

BannerItem _ad(String id, {String? link = 'https://example.test'}) =>
    BannerItem(
      id: id,
      title: 'Title $id',
      subtitle: 'Words $id',
      imageUrl: 'https://example.test/$id.png',
      link: link,
      placement: 'detail_top',
      order: 0,
    );

void main() {
  late _Repository repository;
  late ui.Image poster;
  late ui.Image strip;

  setUpAll(() async {
    poster = await createTestImage(width: 140, height: 100);
    strip = await createTestImage(width: 300, height: 100);
  });

  setUp(() {
    repository = _Repository();
    UrlLauncherPlatform.instance = _NoBrowser();
    BannerCards.closed.clear();
    BannerCards.debugPicture = (_) => _Picture(poster);
  });
  tearDown(() => BannerCards.debugPicture = null);

  Future<void> show(
    WidgetTester tester,
    List<BannerItem> items, {
    double above = 0,
    ScrollController? scroll,
    double textScale = 1,
    TextDirection direction = TextDirection.ltr,
    Size size = const Size(390, 844),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: Directionality(
            textDirection: direction,
            child: Scaffold(
              body: BlocProvider(
                create: (_) => BannersBloc(repository: repository),
                child: CustomScrollView(
                  controller: scroll,
                  slivers: [
                    SliverToBoxAdapter(child: SizedBox(height: above)),
                    SliverToBoxAdapter(
                      child: BannerCards(
                        items: items,
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                      ),
                    ),
                    const SliverToBoxAdapter(
                      child: SizedBox(height: 2000, child: Text('below')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  double below(WidgetTester tester) => tester.getTopLeft(find.text('below')).dy;

  testWidgets('grows into the page instead of landing in one frame', (
    tester,
  ) async {
    await show(tester, [_ad('a')]);
    expect(below(tester), 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final midway = below(tester);
    await tester.pumpAndSettle();
    expect(midway, inExclusiveRange(0, below(tester)));
    expect(tester.getTopRight(find.byType(IconButton)).dx, 390 - 16);
    expect(find.text('home.ad'), findsOneWidget);
  });

  test('the next page has its adverts before the server answers', () async {
    final server = _Slow();
    final first = BannersBloc(repository: server)..add(const BannersLoad('d'));
    addTearDown(first.close);
    await pumpEventQueue();
    expect(first.state.items, isEmpty);
    server.answer.complete(Success([_ad('a')]));
    await pumpEventQueue();
    expect(first.state.items.single.id, 'a');

    server.answer = Completer();
    final next = BannersBloc(repository: server)..add(const BannersLoad('d'));
    final elsewhere = BannersBloc(repository: server)
      ..add(const BannersLoad('home'));
    addTearDown(next.close);
    addTearDown(elsewhere.close);
    await pumpEventQueue();
    expect(next.state.items.single.id, 'a');
    expect(elsewhere.state.items, isEmpty);

    server.answer.complete(const Success([]));
    await pumpEventQueue();
    expect(next.state.items, isEmpty);
  });

  testWidgets('a picture that fails, and no adverts, leave no gap', (
    tester,
  ) async {
    BannerCards.debugPicture = (_) => _Picture(null);
    await show(tester, [_ad('a')]);
    await tester.pumpAndSettle();
    expect(below(tester), 0);
    await show(tester, const []);
    await tester.pumpAndSettle();
    expect(below(tester), 0);
    expect(repository.seen, isEmpty);
  });

  testWidgets('the picture is whole, whatever its shape', (tester) async {
    await show(tester, [_ad('a')]);
    await tester.pumpAndSettle();
    final small = tester.getSize(find.byType(Image).last);
    expect(small.width / small.height, closeTo(1.4, 0.01));

    BannerCards.debugPicture = (_) => _Picture(strip);
    await show(tester, [_ad('b')]);
    await tester.pumpAndSettle();
    final wide = tester.getSize(find.byType(Image).last);
    expect(wide.width, 358);
    expect(wide.width / wide.height, closeTo(3, 0.01));
  });

  testWidgets('counts a view only once half of it has been on screen', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await show(tester, [_ad('a')], above: 1200, scroll: scroll);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    expect(repository.seen, isEmpty);

    scroll.jumpTo(600);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(repository.seen, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(repository.seen, ['a']);
    scroll.jumpTo(620);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(repository.seen, ['a']);
  });

  testWidgets('counts a view on a page nobody scrolls', (tester) async {
    await show(tester, [_ad('a')]);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    expect(repository.seen, ['a']);
  });

  testWidgets('scrolled past before it came, it waits to be scrolled to', (
    tester,
  ) async {
    final scroll = ScrollController(initialScrollOffset: 700);
    addTearDown(scroll.dispose);
    await show(tester, [_ad('a')], above: 600, scroll: scroll);
    await tester.pumpAndSettle();
    expect(below(tester), -100);
    scroll.jumpTo(500);
    await tester.pumpAndSettle();
    expect(find.text('Title a'), findsOneWidget);
    expect(below(tester), greaterThan(100));
  });

  testWidgets('without a link it is no button and counts no tap', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await show(tester, [_ad('a', link: null)]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Title a'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(repository.tapped, isEmpty);
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('Title a'))),
      isNot(isSemantics(isButton: true)),
    );

    await show(tester, [_ad('b')]);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('Title b'))),
      isSemantics(isButton: true, hasTapAction: true),
    );
    await tester.tap(find.text('Title b'));
    await tester.pumpAndSettle();
    expect(repository.tapped, ['b']);
    // Said, not thrown.
    expect(find.text('anilist.browser_failed'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('closed, it folds away and stays away', (tester) async {
    await show(tester, [_ad('a')]);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(below(tester), 0);
    expect(repository.tapped, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await show(tester, [_ad('a')]);
    await tester.pumpAndSettle();
    expect(below(tester), 0);
  });

  testWidgets('several take turns at one height, and a swipe turns them', (
    tester,
  ) async {
    BannerCards.debugPicture = (item) =>
        _Picture(item.id == 'a' ? poster : strip);
    await show(tester, [_ad('a'), _ad('b')]);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    double opacity(String id) => tester
        .widget<AnimatedOpacity>(
          find.ancestor(
            of: find.text('Title $id'),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;
    expect((opacity('a'), opacity('b')), (1, 0));
    final height = below(tester);

    await tester.pump(BannerCards.turn);
    await tester.pump(const Duration(seconds: 1));
    expect((opacity('a'), opacity('b')), (0, 1));
    expect(below(tester), height);
    await tester.pump(const Duration(seconds: 1));
    expect(repository.seen, ['a', 'b']);

    await tester.fling(find.text('Title b'), const Offset(200, 0), 900);
    await tester.pump(const Duration(milliseconds: 400));
    expect((opacity('a'), opacity('b')), (1, 0));
    await tester.pumpWidget(const SizedBox());
  });

  for (final direction in TextDirection.values) {
    testWidgets('fits a narrow phone at twice the text, ${direction.name}', (
      tester,
    ) async {
      for (final picture in [poster, strip]) {
        BannerCards.debugPicture = (_) => _Picture(picture);
        await show(
          tester,
          [_ad('${picture.width}')],
          textScale: 2,
          direction: direction,
          size: const Size(320, 640),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('a tablet gets a card, not a strip', (tester) async {
    await show(tester, [_ad('a')], size: const Size(1100, 800));
    await tester.pumpAndSettle();
    expect(tester.getTopRight(find.byType(IconButton)).dx, 16 + 560);
  });
}
