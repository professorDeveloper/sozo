import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/subtitles/subtitle_translation_service.dart';

Dio _refuses(Map<String, List<String>> headers) => Dio()
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (o, handler) => handler.reject(
        DioException.badResponse(
          statusCode: 429,
          requestOptions: o,
          response: Response(
            requestOptions: o,
            statusCode: 429,
            headers: Headers.fromMap(headers),
          ),
        ),
      ),
    ),
  );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });
  tearDown(getIt.reset);

  Future<String> said(Map<String, List<String>> headers) async {
    getIt.registerSingleton<Dio>(_refuses(headers));
    try {
      await SubtitleTranslationService().translate(
        sourceUrl: 'https://a.b/c.srt',
        targetLang: 'uz',
      );
    } on SubtitleDailyLimitReached catch (e) {
      return e.message;
    }
    return '';
  }

  test('the day is used up', () async {
    expect(await said({}), 'manga.translate_daily_limit');
  });

  test('too fast is not "come back tomorrow"', () async {
    expect(
      await said({
        'Retry-After': ['4'],
      }),
      'social.error_rate_limited',
    );
  });
}
