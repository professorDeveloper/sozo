// The update dialog and the page of a forced update, with the longest notes the
// server keeps, in the languages and text sizes that break first.
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/features/app_updater/domain/entities/app_version_check.dart';
import 'package:soplay/features/app_updater/presentation/pages/force_update_page.dart';
import 'package:soplay/features/app_updater/presentation/widgets/update_dialog.dart';

final _long = [
  'Folders for your list, and one title for tonight.',
  '',
  for (var i = 1; i <= 20; i++)
    '- **Feature number $i** does something worth a line or two of words here.',
].join('\n');

AppVersionCheck _check({String? notes, String? store}) => AppVersionCheck(
  platform: 'android',
  updateAvailable: true,
  forceUpdate: false,
  version: 10,
  minVersion: 1,
  downloadUrl: 'https://cdn/sozo.apk',
  storeUrl: store,
  releaseNotes: notes,
);

void main() {
  Future<void> open(
    WidgetTester tester, {
    required Size size,
    double text = 1,
    String language = 'en',
    TargetPlatform platform = TargetPlatform.android,
    Widget? page,
    AppVersionCheck? check,
    ValueChanged<bool?>? onAnswer,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Localization.load(
      Locale(language),
      translations: Translations(
        jsonDecode(
              File('assets/translations/$language.json').readAsStringSync(),
            )
            as Map<String, dynamic>,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: platform),
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: text,
          maxScaleFactor: text,
          child: child!,
        ),
        home:
            page ??
            Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  final answer = await showUpdateDialog(context, check!);
                  onAnswer?.call(answer);
                },
                child: const Text('open'),
              ),
            ),
      ),
    );
    if (page == null) {
      await tester.tap(find.text('open'));
    }
    await tester.pumpAndSettle();
  }

  for (final language in ['en', 'uz', 'ru', 'de', 'ar']) {
    testWidgets('$language: long notes on a small phone in large text', (
      tester,
    ) async {
      bool? answer;
      await open(
        tester,
        size: const Size(320, 568),
        text: 1.6,
        language: language,
        check: _check(notes: _long),
        onAnswer: (value) => answer = value,
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('**'), findsNothing);
      expect(find.textContaining('v10'), findsNothing);
      final update = find.text('update.now'.trIn(language));
      expect(update.hitTestable(), findsOneWidget);

      final last = find.textContaining('Feature number 20');
      expect(last.hitTestable(), findsNothing);
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -12000),
      );
      await tester.pumpAndSettle();
      expect(last.hitTestable(), findsOneWidget);

      await tester.tap(update);
      await tester.pumpAndSettle();
      expect(answer, isTrue);
    });

    testWidgets('$language: a forced update keeps its button on screen', (
      tester,
    ) async {
      var updates = 0;
      await open(
        tester,
        size: const Size(320, 568),
        text: 1.6,
        language: language,
        page: ForceUpdatePage(
          check: _check(notes: _long),
          onUpdate: (_) async => updates++,
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('update.now'.trIn(language)));
      expect(updates, 1);
    });
  }

  testWidgets('lead words are bold and the rest is not', (tester) async {
    await open(
      tester,
      size: const Size(390, 844),
      check: _check(notes: 'Tagline.\n\n- **Folders** in My List'),
    );
    final line = tester.widget<Text>(find.text('Folders in My List'));
    final [lead, rest] = (line.textSpan! as TextSpan).children!;
    expect(lead.style?.fontWeight, FontWeight.w700);
    expect(rest.style, isNull);
  });

  testWidgets('without notes it still says what it is', (tester) async {
    await open(
      tester,
      size: const Size(390, 844),
      check: _check(notes: ' '),
    );
    expect(find.text('A new version of the app is available.'), findsOneWidget);
  });

  testWidgets('an iPhone with no store link has nothing to put off', (
    tester,
  ) async {
    bool? answer;
    await open(
      tester,
      size: const Size(390, 844),
      platform: TargetPlatform.iOS,
      check: _check(notes: 'Fixes'),
      onAnswer: (value) => answer = value,
    );
    expect(find.text('Later'), findsNothing);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(answer, isFalse);
  });

  testWidgets('a remote reads long notes and comes back to the button', (
    tester,
  ) async {
    debugSetTvPlatform(true);
    addTearDown(() => debugSetTvPlatform(false));
    bool? answer;
    await open(
      tester,
      size: const Size(960, 540),
      check: _check(notes: _long),
      onAnswer: (value) => answer = value,
    );
    expect(tester.takeException(), isNull);
    final last = find.textContaining('Feature number 20');
    expect(last.hitTestable(), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    for (var i = 0; i < 12 && last.hitTestable().evaluate().isEmpty; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    expect(last.hitTestable(), findsOneWidget);

    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(answer, isNotNull);
  });
}

extension on String {
  String trIn(String language) {
    Object? at = jsonDecode(
      File('assets/translations/$language.json').readAsStringSync(),
    );
    for (final part in split('.')) {
      at = (at! as Map)[part];
    }
    return at! as String;
  }
}
