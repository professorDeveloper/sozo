// How the title page loads its pictures.
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/entities/cast_entity.dart';
import 'package:soplay/features/detail/domain/entities/related_entity.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_cast_tab.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_hero.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_related.dart';

const _poster = 'https://img.test/poster.jpg';
const _wide = 'https://img.test/wide.jpg';

/// Leaves [url] in memory as a card 192 pixels wide has it.
Future<ui.Image> _hold(WidgetTester tester, String url) async {
  final picture = await tester.runAsync(() => createTestImage(width: 192));
  final key = await ResizeImage(
    CachedNetworkImageProvider(url),
    width: 192,
  ).obtainKey(ImageConfiguration.empty);
  imageCache.putIfAbsent(
    key,
    () => OneFrameImageStreamCompleter(
      SynchronousFuture(ImageInfo(image: picture!.clone())),
    ),
  );
  return picture!;
}

void main() {
  tearDown(() => imageCache.clear());

  Future<void> header(
    WidgetTester tester, {
    Size size = const Size(390, 499),
    double pixels = 3,
    String? banner,
  }) async {
    tester.view.physicalSize = size * pixels;
    tester.view.devicePixelRatio = pixels;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: DetailHeroBackground(
          thumbnail: _poster,
          banner: banner,
          title: 'Fixture',
        ),
      ),
    );
  }

  CachedNetworkImage shown(WidgetTester tester, String url) => tester
      .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
      .singleWhere((i) => i.imageUrl == url);

  testWidgets('the header opens on the poster its card had', (tester) async {
    final card = await _hold(tester, _poster);
    await header(tester);
    final drawn = tester
        .widgetList<RawImage>(find.byType(RawImage))
        .map((i) => i.image)
        .nonNulls;
    expect(drawn.any((i) => i.isCloneOf(card)), isTrue);
  });

  testWidgets('with no card to take it from the header waits', (tester) async {
    await header(tester);
    expect(
      tester
          .widgetList<RawImage>(find.byType(RawImage))
          .where((i) => i.image != null),
      isEmpty,
    );
  });

  testWidgets('the poster is decoded for the room it has', (tester) async {
    await header(tester);
    // 390 wide at two by three is 585 high.
    expect(shown(tester, _poster).memCacheHeight, 1792);
  });

  testWidgets('and so is the wide picture', (tester) async {
    await header(tester, size: const Size(1024, 446), pixels: 2, banner: _wide);
    expect(shown(tester, _wide).memCacheHeight, 1152);
  });

  testWidgets('the artwork ends before the header does', (tester) async {
    await header(tester, size: const Size(390, 421.3));
    final foot = tester.getRect(find.byType(DetailHeroBackground)).bottom;
    expect(
      tester.getRect(find.byType(CachedNetworkImage)).bottom,
      lessThanOrEqualTo(foot - 1),
    );
  });

  testWidgets('similar titles and the cast name the site they ask', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                DetailRelatedSection(
                  related: [
                    RelatedEntity(
                      provider: 'src',
                      externalId: '2',
                      title: 'Alike',
                      description: '',
                      slug: '',
                      contentUrl: 'https://src.test/alike',
                      thumbnail: _poster,
                      year: null,
                      rating: 0,
                      qualities: [],
                      category: '',
                    ),
                  ],
                ),
                DetailCastTab(
                  cast: [CastEntity(id: '1', name: 'Someone', image: _wide)],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    for (final url in [_poster, _wide]) {
      expect(
        shown(tester, url).httpHeaders?['Referer'],
        'https://img.test/',
        reason: url,
      );
    }
    expect(shown(tester, _poster).memCacheWidth! % 64, 0);
  });
}
