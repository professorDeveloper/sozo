// The one line that says why a title is here, in every language of the app.
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/core/localization/borrowed_localizations.dart';
import 'package:soplay/features/tonight/domain/tonight_candidate.dart';
import 'package:soplay/features/tonight/presentation/widgets/tonight_words.dart';

import 'tonight_support.dart';

class _Translations extends AssetLoader {
  const _Translations();
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      jsonDecode(File('$path/${_fileOf(locale)}').readAsStringSync())
          as Map<String, dynamic>;
}

String _fileOf(Locale locale) => '${locale.languageCode}.json';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  final languages = [
    for (final file in Directory('assets/translations').listSync())
      if (file.path.endsWith('.json'))
        file.uri.pathSegments.last.replaceAll('.json', ''),
  ]..sort();

  test('there are languages to check', () => expect(languages.length, 16));

  for (final language in languages) {
    testWidgets('$language says it whole', (tester) async {
      late BuildContext at;
      await tester.pumpWidget(
        EasyLocalization(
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
                  at = context;
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final now = DateTime(2026, 12, 30);
      final said = [
        for (final reason in [
          SavedReason(since: DateTime(2026, 11, 5)),
          SavedReason(since: DateTime(2025, 3, 5)),
          const SavedReason(),
          const WatchLaterReason(),
          const LikeReason('Heat'),
          const OnDeviceReason(),
          const RailReason('Popular'),
        ])
          tonightReasonText(
            at,
            TonightCandidate(movie: movie('Up'), reason: reason),
            now: now,
          ),
      ];
      for (final line in said) {
        expect(line.trim(), isNotEmpty);
        expect(line, isNot(contains('tonight.')), reason: 'a key, not a text');
        expect(line, isNot(matches(RegExp(r'\{\w*\}'))), reason: line);
      }
      expect(said.toSet().length, said.length, reason: '$said');
      expect(said[4], contains('Heat'));
      final since = {
        'en': 'In your list since November',
        'ru': 'В вашем списке с ноября',
        'uz': "Ro'yxatingizda noyabrdan beri turibdi",
        'ku': 'Ji 11/2026 ve di lîsteya te de ye',
        'yue': '由11月起就喺你嘅清單',
      }[language];
      if (since != null) expect(said.first, since);
    });
  }
}
