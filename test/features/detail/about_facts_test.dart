// The About tab has to be readable at a glance, not eight identical cards.
//
// Every fact used to be the same grey box with an uppercase grey label over a
// value, so nothing distinguished the studio from the rank from the status and
// finding one meant reading all of them. Two things carry meaning now, and
// neither invents any data: each fact gets the icon of the KIND of thing it is,
// and status — the one fact whose value is a state rather than a value — is
// coloured by that state.
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/core/format/duration_text.dart';
import 'package:soplay/core/localization/borrowed_localizations.dart';
import 'package:soplay/core/widgets/flip_clock.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/detail/domain/entities/record_info.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_about_tab.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_empty_state.dart';
import 'package:soplay/features/detail/presentation/widgets/fact_text.dart';

class _Translations extends AssetLoader {
  const _Translations();
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      jsonDecode(
            File(
              'assets/translations/${locale.languageCode}.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
}

/// Every label key a RecordFact is built with anywhere in the app. Kept here so
/// that adding a fact without giving it an icon fails a test rather than
/// quietly falling back to a generic one.
const _allFactKeys = <String>[
  'detail.about_studio',
  'detail.about_author',
  'detail.about_source',
  'detail.about_episodes',
  'detail.about_chapters',
  'detail.about_volumes',
  'detail.about_seasons',
  'detail.about_rank',
  'detail.about_status',
  'detail.about_format',
  'detail.about_network',
  'detail.about_budget',
  'detail.about_collection',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  Future<void> pumpAbout(
    WidgetTester tester,
    RecordInfo record, {
    String language = 'en',
  }) async {
    await tester.pumpWidget(
      EasyLocalization(
        key: ValueKey(language),
        supportedLocales: [Locale(language)],
        startLocale: Locale(language),
        path: 'assets/translations',
        assetLoader: const _Translations(),
        saveLocale: false,
        child: Builder(
          builder: (context) => MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: [
              ...kBorrowedLocalizationsDelegates,
              ...context.localizationDelegates,
            ],
            home: Scaffold(
              body: SingleChildScrollView(
                child: DetailAboutTab(record: record),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  RecordInfo recordOf(List<RecordFact> facts) =>
      RecordInfo(facts: facts, tags: const []);

  testWidgets('every fact kind has an icon of its own', (tester) async {
    // The point of the icons is that they DIFFER — a set where several share a
    // glyph is back to "find it by reading every one".
    await pumpAbout(
      tester,
      recordOf([for (final k in _allFactKeys) RecordFact(k, 'value')]),
    );

    final icons = tester
        .widgetList<Icon>(find.byType(Icon))
        .map((i) => i.icon)
        .toList();
    expect(icons, hasLength(_allFactKeys.length));
    expect(
      icons.toSet(),
      hasLength(_allFactKeys.length),
      reason: 'two facts share a glyph, so neither can be found by shape',
    );
    expect(
      icons,
      isNot(contains(Icons.info_rounded)),
      reason:
          'info_rounded is the fallback — a fact reaching it means the icon '
          'map was not updated when the fact was added',
    );
  });

  group('status is coloured by the state it reports', () {
    Future<Color?> colourOf(WidgetTester tester, String status) async {
      await pumpAbout(
        tester,
        recordOf([RecordFact('detail.about_status', status)]),
      );
      return tester.widget<Icon>(find.byType(Icon)).color;
    }

    testWidgets('something still going is green', (tester) async {
      expect(await colourOf(tester, 'Releasing'), const Color(0xFF3FB950));
      expect(
        await colourOf(tester, 'Returning Series'),
        const Color(0xFF3FB950),
      );
    });

    testWidgets('something over is grey', (tester) async {
      expect(await colourOf(tester, 'Finished'), const Color(0xFF8B949E));
      expect(await colourOf(tester, 'Ended'), const Color(0xFF8B949E));
    });

    testWidgets('something stopped is red', (tester) async {
      expect(await colourOf(tester, 'Cancelled'), const Color(0xFFE5484D));
      expect(await colourOf(tester, 'Hiatus'), const Color(0xFFE5484D));
    });

    testWidgets('and a status nobody recognises is left neutral', (
      tester,
    ) async {
      // A wrong colour is worse than none: it states something about the title
      // that nothing established.
      final c = await colourOf(tester, 'Something new');
      expect(c, isNot(const Color(0xFF3FB950)));
      expect(c, isNot(const Color(0xFFE5484D)));
    });
  });

  testWidgets('no other fact is coloured', (tester) async {
    // Colour has to mean something. Used for decoration it stops being able to
    // say "this one is still airing".
    await pumpAbout(
      tester,
      recordOf([
        RecordFact('detail.about_studio', 'Bones'),
        RecordFact('detail.about_rank', '#6 highest rated'),
      ]),
    );

    for (final icon in tester.widgetList<Icon>(find.byType(Icon))) {
      expect(icon.color, isNot(const Color(0xFF3FB950)));
      expect(icon.color, isNot(const Color(0xFF8B949E)));
    }
  });

  testWidgets('a record with nothing in it says so', (tester) async {
    await pumpAbout(tester, recordOf(const []));
    // It used to draw a bare SizedBox.shrink. The detail page stretches this
    // pane to nearly the window's height, so nothing at all read as a page
    // that had failed rather than a record with nothing in it.
    expect(find.byType(DetailEmptyState), findsOneWidget);
    // Real translations are loaded here, so this is the sentence itself.
    expect(find.text('Nothing to show about this title yet.'), findsOneWidget);
    // One icon, the empty state's — and none of the per-fact ones.
    expect(find.byType(Icon), findsOneWidget);
  });

  group('the values are in the viewer\'s language', () {
    const facts = [
      RecordFact('detail.about_status', 'Finished', raw: 'FINISHED'),
      RecordFact('detail.about_source', 'Light novel', raw: 'LIGHT_NOVEL'),
      RecordFact('detail.about_format', 'TV short', raw: 'TV_SHORT'),
      RecordFact('detail.about_episodes', '1124', raw: 1124),
      RecordFact('detail.about_budget', r'$165M', raw: 165000000),
      RecordFact(
        'detail.about_rank',
        '#3 most popular',
        raw: AnilistRank(rank: 3, popular: true, season: 'FALL', year: 2023),
      ),
    ];

    testWidgets('Uzbek', (tester) async {
      await pumpAbout(tester, recordOf(facts), language: 'uz');
      expect(find.text('Tugallangan'), findsOneWidget);
      expect(find.text('Ranobe'), findsOneWidget);
      expect(find.text('Qisqa serial'), findsOneWidget);
      expect(find.text('1\u00A0124'), findsOneWidget);
      expect(find.textContaining('mln'), findsOneWidget);
      expect(
        find.text('Mashhurlik bo‘yicha 3-o‘rin · Kuz 2023'),
        findsOneWidget,
      );
      // The colour is the state's, whatever it is called.
      expect(
        tester
            .widgetList<Icon>(find.byType(Icon))
            .map((i) => i.color)
            .contains(const Color(0xFF8B949E)),
        isTrue,
      );
    });

    testWidgets('English reads as it did', (tester) async {
      await pumpAbout(tester, recordOf(facts));
      expect(find.text('Finished'), findsOneWidget);
      expect(find.text('Light novel'), findsOneWidget);
      expect(find.text('TV short'), findsOneWidget);
      expect(find.text(r'$165M'), findsOneWidget);
    });

    for (final language in const ['ku', 'ckb', 'yue']) {
      testWidgets('$language, which intl has no numbers for', (tester) async {
        await pumpAbout(tester, recordOf(facts), language: language);
        expect(tester.takeException(), isNull);
        expect(find.text('1,124'), findsOneWidget);
      });
    }

    testWidgets('a word nobody has translated is shown as it came', (
      tester,
    ) async {
      await pumpAbout(
        tester,
        recordOf(const [
          RecordFact('detail.about_status', 'On loan', raw: 'ON_LOAN'),
        ]),
        language: 'uz',
      );
      expect(find.text('On loan'), findsOneWidget);
    });

    testWidgets('length and country, for the line under the title', (
      tester,
    ) async {
      await pumpAbout(tester, recordOf(const []), language: 'uz');
      expect(lengthText('24 min'), '24 daqiqa');
      expect(lengthText('1h 40m'), '1 soat 40 daqiqa');
      expect(countryText('Japan'), 'Yaponiya');
      expect(countryText('United States of America'), 'AQSH');
      expect(countryText('US'), 'AQSH');
      expect(countryText('Rossiya'), 'Rossiya');
    });
  });

  group('the next episode', () {
    DateTime inDays(int n) {
      final now = DateTime.now();
      return DateTime(now.year, now.month, now.day + n);
    }

    testWidgets('counts down to an exact moment and says when it is', (
      tester,
    ) async {
      final at = DateTime(2126, 1, 2, 20, 30);
      await pumpAbout(tester, RecordInfo(nextEpisode: 4, nextAiringAt: at));
      expect(find.byType(FlipClock), findsOneWidget);
      expect(find.text('Episode 4 airs in'), findsOneWidget);
      expect(
        find.text('Wednesday, January 2, 8:30 PM your time'),
        findsOneWidget,
      );
    });

    testWidgets('without a number it does not make one up', (tester) async {
      await pumpAbout(tester, RecordInfo(nextAiringAt: inDays(3)));
      expect(find.text('Next episode'), findsOneWidget);
      expect(find.textContaining('null'), findsNothing);
    });

    testWidgets('that has just begun is airing, not a clock at zero', (
      tester,
    ) async {
      await pumpAbout(
        tester,
        RecordInfo(
          nextEpisode: 4,
          nextAiringAt: DateTime.now().subtract(const Duration(minutes: 5)),
        ),
      );
      expect(find.text('Airing now'), findsOneWidget);
      expect(find.byType(FlipClock), findsNothing);
    });

    for (final (days, words) in const [
      (-1, 'Airing now'),
      (0, 'Today'),
      (1, 'Tomorrow'),
      (4, 'In 4 d'),
    ]) {
      testWidgets('with a day and no hour, $days days away: $words', (
        tester,
      ) async {
        await pumpAbout(
          tester,
          RecordInfo(
            nextSeason: 2,
            nextEpisode: 3,
            nextAiringAt: inDays(days),
            nextAiringIsDateOnly: true,
          ),
        );
        expect(find.byType(FlipClock), findsNothing);
        expect(find.text(words), findsOneWidget);
        expect(find.textContaining('Season 2 · Episode 3'), findsOneWidget);
        expect(find.textContaining('your time'), findsNothing);
      });
    }

    testWidgets('long gone is not shown at all', (tester) async {
      for (final dateOnly in [true, false]) {
        await pumpAbout(
          tester,
          RecordInfo(
            nextEpisode: 3,
            nextAiringAt: inDays(-3),
            nextAiringIsDateOnly: dateOnly,
          ),
        );
        expect(find.byType(DetailEmptyState), findsOneWidget);
      }
    });
  });
}
