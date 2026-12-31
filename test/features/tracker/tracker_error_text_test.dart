import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/features/anilist/data/anilist_api.dart';
import 'package:soplay/features/anilist/domain/anilist_error_text.dart';
import 'package:soplay/features/mal/data/mal_constants.dart';
import 'package:soplay/features/mal/domain/mal_error_text.dart';
import 'package:soplay/features/trakt/data/trakt_api.dart';
import 'package:soplay/features/trakt/presentation/trakt_hub_controller.dart';

AnilistApi _refusing(int status) => AnilistApi(
  dio: Dio()
    ..interceptors.add(
      InterceptorsWrapper(
        onRequest: (o, handler) => handler.reject(
          DioException.badResponse(
            statusCode: status,
            requestOptions: o,
            response: Response(
              requestOptions: o,
              statusCode: status,
              data: const {
                'errors': [
                  {'message': 'The AniList API has been temporarily disabled'},
                ],
              },
            ),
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

  Future<String> search(AnilistApi api) async {
    try {
      await api.searchMedia('Frieren');
    } catch (e) {
      return anilistErrorText(e, 'anilist.browse_failed');
    }
    return 'found';
  }

  test(
    'AniList switched off is said as such, also while we hold back',
    () async {
      final api = _refusing(403);
      expect(await search(api), 'anilist.service_down');
      expect(await search(api), 'anilist.service_down');
    },
  );

  test('a query AniList did not like falls back to the plain words', () async {
    expect(await search(_refusing(400)), 'anilist.browse_failed');
  });

  test('AniList being busy asks to wait', () async {
    expect(await search(_refusing(429)), 'anilist.calendar_rate_limited');
  });

  test('MyAnimeList: an ended connection, or the plain words', () {
    expect(
      malErrorText(const MalException('x', expired: true), 'mal.save_failed'),
      'errors.link_expired',
    );
    expect(
      malErrorText(const MalException('invalid_token'), 'mal.save_failed'),
      'mal.save_failed',
    );
  });

  test('Trakt: by status, never the English of the exception', () {
    String said(int? status) =>
        TraktHubController.describe(TraktException('Trakt says', status));
    expect(said(401), 'errors.link_expired');
    expect(said(429), 'social.error_rate_limited');
    expect(said(null), 'trakt.unavailable');
    expect(TraktHubController.describe(StateError('x')), 'trakt.unavailable');
  });
}
