import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/home/domain/home_rail.dart';
import 'package:soplay/features/home/presentation/widgets/home_movie_section.dart';

/// Resolves [homeRailHeight] for a poster rail's card under a given text size.
Future<double> railHeight(WidgetTester tester, {double textScale = 1}) async {
  late double height;
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Builder(
        builder: (context) {
          height = homeRailHeight(context, posterHeight: homeRailPosterHeight);
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return height;
}

void main() {
  group('ids', () {
    test('are unique and stable-looking', () {
      final ids = HomeRail.values.map((r) => r.id).toList();
      expect(ids.toSet().length, ids.length);
      for (final id in ids) {
        expect(RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(id), isTrue, reason: id);
      }
    });

    test('the defaults cover every rail exactly once', () {
      // A rail missing from the defaults would never appear on a fresh
      // install, and one listed twice would render twice.
      expect(HomeRail.defaults.toSet(), HomeRail.values.toSet());
      expect(HomeRail.defaults.length, HomeRail.values.length);
    });

    test('the defaults are the order Home has always had', () {
      expect(HomeRail.defaults.map((r) => r.id).toList(), [
        'hero',
        'resume',
        'tonight',
        'new_releases',
        'genres',
        'picked_for_you',
        'live_tv',
        'watch_services',
        'catalogue',
      ]);
    });
  });

  group('default visibility', () {
    test('streaming services are enabled by default', () {
      expect(HomeRail.watchServices.isOptIn, isFalse);
      expect(HomeRail.catalogue.isOptIn, isFalse);
      expect(HomeRail.liveTv.isOptIn, isFalse);
    });

    test('the default home includes streaming services', () {
      final shown = visibleRails(HomeRail.defaults, HomeRail.optIn);
      expect(shown.contains(HomeRail.watchServices), isTrue);
      expect(shown.contains(HomeRail.catalogue), isTrue);
    });

    test('and it shows once it is taken out of the hidden set', () {
      final shown = visibleRails(HomeRail.defaults, const {});
      expect(shown.contains(HomeRail.watchServices), isTrue);
    });
  });

  group('placing a band where it was offered', () {
    test('an accepted band lands under the one it was offered beneath', () {
      // The card sits after Genres. Taking it up used to drop the band
      // wherever the defaults put it — three rails further down — so the thing
      // you just agreed to appeared somewhere you were not looking.
      final out = placeRailAfter(
        ['hero', 'resume', 'genres', 'live_tv', 'watch_services', 'catalogue'],
        'watch_services',
        'genres',
      );
      expect(out, [
        'hero',
        'resume',
        'genres',
        'watch_services',
        'live_tv',
        'catalogue',
      ]);
    });

    test('and moving it backwards works the same way', () {
      expect(placeRailAfter(['a', 'b', 'c'], 'a', 'c'), ['b', 'c', 'a']);
    });

    test('an id that is already there is left alone', () {
      expect(
        placeRailAfter(
          ['hero', 'genres', 'watch_services'],
          'watch_services',
          'genres',
        ),
        ['hero', 'genres', 'watch_services'],
      );
    });

    test('and an unknown id changes nothing', () {
      // A stored order can name a band this version has dropped. Re-ordering
      // around it must not quietly delete it.
      expect(placeRailAfter(['a', 'b'], 'zzz', 'a'), ['a', 'b']);
      expect(placeRailAfter(['a', 'b'], 'a', 'zzz'), ['a', 'b']);
      expect(placeRailAfter(['a', 'b'], 'a', 'a'), ['a', 'b']);
    });
  });

  group('repairing a stored order', () {
    test('nothing stored gives the defaults', () {
      expect(sanitizeRailOrder(const []), HomeRail.defaults);
    });

    test('a stored order is kept', () {
      final out = sanitizeRailOrder([
        'catalogue',
        'resume',
        'hero',
        'genres',
        'live_tv',
      ]);
      expect(out.map((r) => r.id).toList(), [
        'catalogue',
        'resume',
        // Newer than this stored order too, but anchored beside Continue
        // Watching rather than buried at the end.
        'tonight',
        'new_releases',
        'hero',
        'genres',
        // Anchored under the genre chips.
        'picked_for_you',
        'live_tv',
        // Appended, because it is newer than this stored order. Being in the
        // order is not being on Home: it still decides for itself whether it
        // has anything to show.
        'watch_services',
      ]);
    });

    test('an id this build does not know is dropped', () {
      // A rail removed in a later version. Keeping it would be a null in the
      // render loop.
      final out = sanitizeRailOrder(['hero', 'shorts_rail', 'catalogue']);
      expect(out.contains(HomeRail.hero), isTrue);
      expect(
        out.length,
        HomeRail.values.length,
        reason: 'the rest is appended',
      );
    });

    test('a duplicate is dropped', () {
      // A rail in two places would render twice, and the second copy would be
      // the one nobody can explain.
      final out = sanitizeRailOrder(['hero', 'hero', 'catalogue']);
      expect(out.where((r) => r == HomeRail.hero).length, 1);
    });

    test('a rail added since the order was written is appended', () {
      // The upgrade case. Without this a new rail is invisible until somebody
      // happens to open the customizer.
      final out = sanitizeRailOrder(['catalogue', 'hero']);
      expect(out.first, HomeRail.catalogue);
      expect(out.toSet(), HomeRail.values.toSet());
    });

    test('an order of nothing but junk falls back whole', () {
      // A home screen with no bands is not a preference, it is a broken
      // screen.
      expect(
        sanitizeRailOrder(['nonsense', 'more_nonsense']),
        HomeRail.defaults,
      );
    });
  });

  group('hiding', () {
    test('a hidden rail is left out', () {
      final out = visibleRails(HomeRail.defaults, {'genres', 'live_tv'});
      expect(out.contains(HomeRail.genres), isFalse);
      expect(out.contains(HomeRail.liveTv), isFalse);
      expect(out.contains(HomeRail.catalogue), isTrue);
    });

    test('the order survives hiding', () {
      // A hidden rail keeps its place, so switching it back on puts it where
      // it was rather than at the end.
      final order = [HomeRail.catalogue, HomeRail.hero, HomeRail.resume];
      final out = visibleRails(order, {'hero'});
      expect(out.map((r) => r.id).toList(), ['catalogue', 'resume']);
    });

    test('hiding everything still leaves something to look at', () {
      // The dead end this guards: a blank screen whose only way back is a
      // customizer nobody who just blanked their home screen would think to
      // open.
      final out = visibleRails(HomeRail.defaults, {
        for (final r in HomeRail.values) r.id,
      });
      expect(out, isNotEmpty);
      expect(out.single, HomeRail.catalogue);
    });

    test('hiding nothing shows everything', () {
      expect(visibleRails(HomeRail.defaults, const {}), HomeRail.defaults);
    });
  });

  group('labels', () {
    test('every rail names a key under home_rails.', () {
      for (final r in HomeRail.values) {
        expect(r.labelKey.startsWith('home_rails.'), isTrue, reason: r.id);
      }
    });
  });

  group('rail geometry', () {
    testWidgets('a poster rail is its cover plus its caption', (tester) async {
      // The 6dp gap, a 12.5pt title line at 1.25 and an 11pt second at 1.3.
      expect(
        await railHeight(tester) - homeRailPosterHeight,
        closeTo(35.925, 0.01),
      );
    });

    testWidgets('grows with the text scale, and only by the caption', (
      tester,
    ) async {
      // The defect this guards: the height was flat while the caption inside it
      // grew, and the cover above the caption is the Column's Expanded child —
      // so every point the caption gained was taken out of the artwork, which
      // at 2x left a 110x162 poster squeezed to 110x134 and cropped.
      final normal = await railHeight(tester);
      final large = await railHeight(tester, textScale: 2);
      // Both caption lines at double size, the 6dp gap unchanged.
      expect(large - normal, closeTo(29.925, 0.01));
      expect(large - homeRailPosterHeight, closeTo(65.85, 0.01));
    });

    testWidgets('is monotonic across the scales people actually pick', (
      tester,
    ) async {
      var previous = 0.0;
      for (final scale in const [0.85, 1.0, 1.15, 1.3, 1.5, 2.0]) {
        final height = await railHeight(tester, textScale: scale);
        expect(height, greaterThan(previous), reason: 'text scale $scale');
        previous = height;
      }
    });

    testWidgets('a card with no second line reserves one line less', (
      tester,
    ) async {
      // The downloads rail, whose card carries a title and nothing under it.
      late double withSubtitle;
      late double titleOnly;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: Builder(
            builder: (context) {
              withSubtitle = homeRailCaptionHeight(context);
              titleOnly = homeRailCaptionHeight(context, subtitle: false);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(withSubtitle - titleOnly, closeTo(11 * 1.5 * 1.3, 0.01));
    });
  });

  group("a computer's first row of posters", () {
    const all = HomeRail.defaults;

    test('stands under the hero and Continue Watching', () {
      expect(firstRowPlace(all, all), all.indexOf(HomeRail.resume) + 1);
      final hidden = visibleRails(all, {'resume'});
      expect(firstRowPlace(all, hidden), 1);
      expect(firstRowPlace(all, visibleRails(all, {'hero', 'resume'})), 0);
    });

    test('stays where it is in an order somebody arranged', () {
      final own = sanitizeRailOrder(['genres', 'hero', 'catalogue']);
      expect(firstRowPlace(own, own), isNull);
    });

    test('stays hidden with the catalogue', () {
      expect(firstRowPlace(all, visibleRails(all, {'catalogue'})), isNull);
    });
  });
}
