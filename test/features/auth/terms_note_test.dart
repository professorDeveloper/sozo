import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/core/constants/legal_links.dart';
import 'package:soplay/features/auth/presentation/widgets/terms_note.dart';

class _Translations extends AssetLoader {
  const _Translations();
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      jsonDecode(File('assets/translations/uz.json').readAsStringSync())
          as Map<String, dynamic>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every language marks both links once', () {
    final files = Directory('assets/translations')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'));
    expect(files, isNotEmpty);
    for (final file in files) {
      final text =
          ((jsonDecode(file.readAsStringSync()) as Map)['auth']
                  as Map)['terms_agree']
              as String;
      for (final tag in ['t', 'p']) {
        expect(
          RegExp('<$tag>[^<]+</$tag>').allMatches(text).length,
          1,
          reason: '${file.path}: <$tag>',
        );
      }
    }
  });

  testWidgets('the sentence reads whole and both links open', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    final opened = <String>[];
    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('uz')],
        path: 'unused',
        assetLoader: const _Translations(),
        child: Builder(
          builder: (context) => MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            home: Scaffold(body: TermsNote(open: (u) async => opened.add(u))),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rich = tester.widget<RichText>(
      find.descendant(
        of: find.byType(TermsNote),
        matching: find.byType(RichText),
      ),
    );
    expect(
      rich.text.toPlainText(),
      'Foydalanish shartlari va maxfiylik siyosatiga roziman',
    );
    rich.text.visitChildren((span) {
      final tap = span is TextSpan ? span.recognizer : null;
      if (tap is TapGestureRecognizer) tap.onTap!();
      return true;
    });
    expect(opened, [LegalLinks.terms, LegalLinks.privacy]);
  });
}
