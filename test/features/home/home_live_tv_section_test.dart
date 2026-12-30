import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/features/home/presentation/widgets/home_live_tv_section.dart';
import 'package:soplay/features/live_tv/data/live_tv_service.dart';

class _Service extends LiveTvService {
  _Service() : super(dio: Dio());

  @override
  Future<LivePage> browse({
    String? category,
    String? country,
    String? search,
    int page = 1,
    int limit = 40,
  }) async => LivePage(
    channels: const [LiveChannel(id: 'a', name: 'A', streamUrl: 'https://a.b')],
    page: page,
    total: 1,
    hasMore: false,
  );
}

void main() {
  setUp(() => getIt.registerSingleton<LiveTvService>(_Service()));
  tearDown(getIt.reset);

  for (final code in ['ar', 'de', 'fr', 'id', 'ru', 'uz', 'vi']) {
    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('the heading fits a small phone, $code x$scale', (
        tester,
      ) async {
        Localization.load(
          Locale(code),
          translations: Translations(
            jsonDecode(
                  File('assets/translations/$code.json').readAsStringSync(),
                )
                as Map<String, dynamic>,
          ),
        );
        tester.view
          ..physicalSize = const Size(320, 700)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(320, 700),
                textScaler: TextScaler.linear(scale),
              ),
              child: Directionality(
                textDirection: code == 'ar'
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: const Scaffold(
                  body: SingleChildScrollView(child: LiveTvSection()),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('live_tv.title'.tr()), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
