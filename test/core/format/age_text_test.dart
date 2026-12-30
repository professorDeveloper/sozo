import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/core/format/age_text.dart';
import 'package:soplay/core/localization/borrowed_localizations.dart';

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

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  final now = DateTime(2026, 12, 30, 12);

  Future<List<String>> ages(WidgetTester tester, String language) async {
    late List<String> said;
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
            home: Builder(
              builder: (context) {
                said = [
                  for (final age in const [
                    Duration(seconds: 5),
                    Duration(minutes: 7),
                    Duration(hours: 5),
                    Duration(days: 6),
                    Duration(days: 40),
                  ])
                    ageText(context, now.subtract(age), now: now),
                ];
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return said;
  }

  testWidgets('a week is counted, and after that it is a date', (tester) async {
    expect(await ages(tester, 'uz'), [
      'hozirgina',
      '7 daqiqa oldin',
      '5 soat oldin',
      '6 kun oldin',
      contains('2026'),
    ]);
    expect(await ages(tester, 'en'), [
      'just now',
      '7 min ago',
      '5 h ago',
      '6 d ago',
      'Nov 20, 2026',
    ]);
  });

  testWidgets('every language has its own words for it', (tester) async {
    final english = await ages(tester, 'en');
    final languages = [
      for (final f in Directory('assets/translations').listSync())
        f.uri.pathSegments.last.split('.').first,
    ]..remove('en');
    expect(languages, hasLength(15));
    for (final language in languages) {
      final said = await ages(tester, language);
      for (var i = 0; i < 4; i++) {
        expect(said[i], isNot(english[i]), reason: language);
      }
      expect(said[1], contains('7'), reason: language);
    }
  });
}
