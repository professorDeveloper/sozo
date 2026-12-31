import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/core/localization/borrowed_localizations.dart';
import 'package:soplay/core/theme/app_theme.dart';

Future<void> prepareTranslations() async {
  SharedPreferences.setMockInitialValues({});
  await EasyLocalization.ensureInitialized();
}

/// Real letters instead of the test font's squares, which are twice as wide.
Future<void> loadRealFonts() async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT']}'
      '/bin/cache/artifacts/material_fonts';
  Future<ByteData> file(String name) async =>
      ByteData.sublistView(await File('$dir/$name').readAsBytes());
  final roboto = FontLoader('Roboto');
  for (final weight in const ['Regular', 'Medium', 'Bold', 'Black']) {
    roboto.addFont(file('Roboto-$weight.ttf'));
  }
  await roboto.load();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(file('MaterialIcons-Regular.otf'))).load();
  await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
        rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
      ))
      .load();
}

void setWindow(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// [home] in the app's theme with the app's own words.
Widget desktopApp({
  Widget? home,
  RouterConfig<Object>? router,
  String language = 'en',
  TransitionBuilder? builder,
}) => EasyLocalization(
  key: ValueKey(language),
  supportedLocales: [Locale(language)],
  startLocale: Locale(language),
  fallbackLocale: Locale(language),
  saveLocale: false,
  path: 'assets/translations',
  assetLoader: const _Words(),
  child: Builder(
    builder: (context) => router == null
        ? MaterialApp(
            theme: AppTheme.dark,
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: [
              ...kBorrowedLocalizationsDelegates,
              ...context.localizationDelegates,
            ],
            builder: builder,
            home: home,
          )
        : MaterialApp.router(
            theme: AppTheme.dark,
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: [
              ...kBorrowedLocalizationsDelegates,
              ...context.localizationDelegates,
            ],
            builder: builder,
            routerConfig: router,
          ),
  ),
);

class _Words extends AssetLoader {
  const _Words();

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) =>
      Future.value(
        jsonDecode(File('$path/${locale.languageCode}.json').readAsStringSync())
            as Map<String, dynamic>,
      );
}
