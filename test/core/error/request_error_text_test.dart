import 'dart:io';

import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/core/error/request_error_text.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/auth/data/datasources/auth_remote_data_source.dart';
import 'package:soplay/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:soplay/features/banners/data/datasources/banners_data_source.dart';
import 'package:soplay/features/banners/data/repositories/banners_repository_impl.dart';
import 'package:soplay/features/comments/data/datasources/comments_data_source.dart';
import 'package:soplay/features/comments/data/repositories/comments_repository_impl.dart';
import 'package:soplay/features/extensions/data/mangayomi_bridge.dart';
import 'package:soplay/features/home/data/datasources/home_data_source.dart';
import 'package:soplay/features/home/data/repositories/home_repository_imp.dart';
import 'package:soplay/features/notifications/data/datasources/notifications_data_source.dart';
import 'package:soplay/features/notifications/data/repositories/notifications_repository_impl.dart';
import 'package:soplay/features/reports/data/datasources/reports_data_source.dart';
import 'package:soplay/features/reports/data/repositories/reports_repository_impl.dart';
import 'package:soplay/features/reports/domain/entities/report_payload.dart';
import 'package:soplay/features/shorts/data/datasources/shorts_remote_data_source.dart';
import 'package:soplay/features/shorts/data/repositories/shorts_repository_impl.dart';

class _Hive implements HiveService {
  @override
  String getCurrentProvider() => 'vidapi';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bridge implements MangayomiBridge {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A server that answers every call with [status] and [message].
Dio _answers(int status, String message) => Dio()
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (o, handler) => handler.reject(
        DioException.badResponse(
          statusCode: status,
          requestOptions: o,
          response: Response(
            requestOptions: o,
            statusCode: status,
            data: {'message': message},
          ),
        ),
      ),
    ),
  );

Dio _offline() => Dio()
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (o, handler) => handler.reject(
        DioException.connectionError(requestOptions: o, reason: 'refused'),
      ),
    ),
  );

String _said(Result<Object?> result) =>
    (result as Failure).error.toString().replaceFirst('Exception: ', '');

DioException _error({
  int? status,
  DioExceptionType type = DioExceptionType.badResponse,
  Object? error,
  Object? data = const {'message': 'Topilmadi'},
}) {
  final options = RequestOptions(path: '/x');
  return DioException(
    requestOptions: options,
    type: type,
    error: error,
    message: 'This exception was thrown because of validateStatus',
    response: status == null
        ? null
        : Response(requestOptions: options, statusCode: status, data: data),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  group('requestErrorText', () {
    final cases = <String, DioException>{
      'errors.unauthorized': _error(status: 401),
      'errors.not_found': _error(status: 404),
      'social.error_rate_limited': _error(status: 429),
      'errors.server': _error(status: 502),
      'errors.unknown': _error(status: 400),
      'errors.timeout': _error(type: DioExceptionType.receiveTimeout),
      'errors.network': _error(type: DioExceptionType.connectionError),
    };
    for (final MapEntry(key: key, value: error) in cases.entries) {
      test('$key for ${error.response?.statusCode ?? error.type.name}', () {
        expect(requestErrorText(error), key);
      });
    }

    test('a socket that failed inside Dio is still the network', () {
      expect(
        requestErrorText(
          _error(
            type: DioExceptionType.unknown,
            error: const SocketException('no route'),
          ),
        ),
        'errors.network',
      );
    });

    test('one call can give a status its own words', () {
      expect(
        requestErrorText(
          _error(status: 409),
          byStatus: const {409: 'auth.error_username_taken'},
        ),
        'auth.error_username_taken',
      );
    });

    test('a blocked account is told so, whatever 403 means to the call', () {
      const own = {403: 'comments.not_allowed'};
      const blocked = {'message': 'Hisobingiz bloklangan', 'reason': null};
      expect(
        requestErrorText(_error(status: 403, data: blocked), byStatus: own),
        'errors.account_blocked',
      );
      expect(
        requestErrorText(_error(status: 403), byStatus: own),
        'comments.not_allowed',
      );
    });

    test('a fault of our own is never printed', () {
      expect(requestErrorText(TypeError()), 'errors.unknown');
    });
  });

  group('no server sentence reaches the screen', () {
    const said = 'Serverda ichki xatolik: E11000 duplicate key';
    final dio = _answers(500, said);
    final calls = <String, Future<Result<Object?>> Function()>{
      'banners': () =>
          BannersRepositoryImpl(BannersDataSource(dio: dio)).list('home'),
      'notifications': () =>
          NotificationsRepositoryImpl(NotificationsDataSource(dio: dio)).list(),
      'comments': () => CommentsRepositoryImpl(
        CommentsDataSource(dio: dio),
      ).getComments(provider: 'p', contentUrl: 'u'),
      'shorts': () => ShortsRepositoryImpl(
        ShortsRemoteDataSource(dio: dio),
      ).getShortsFeed(),
      'home': () => HomeRepositoryImp(
        HomeDataSource(dio: dio),
        hive: _Hive(),
        mangayomi: _Bridge(),
      ).loadHome(),
      'view all': () => HomeRepositoryImp(
        HomeDataSource(dio: dio),
        hive: _Hive(),
        mangayomi: _Bridge(),
      ).loadViewAll(key: 'category', slug: 'films'),
      'login': () => AuthRepositoryImpl(
        AuthRemoteDataSource(dio: dio),
        _Hive(),
      ).login('a', 'b'),
    };
    for (final MapEntry(key: name, value: call) in calls.entries) {
      test(name, () async => expect(_said(await call()), 'errors.server'));
    }
  });

  test('home says it is the network when nothing answered', () async {
    final repo = HomeRepositoryImp(
      HomeDataSource(dio: _offline()),
      hive: _Hive(),
      mangayomi: _Bridge(),
    );
    expect(_said(await repo.loadHome()), 'errors.network');
  });

  test('home keeps what the source itself answered', () async {
    final reported = <String?>[];
    final repo = HomeRepositoryImp(
      HomeDataSource(dio: _answers(502, 'Request failed with status code 403')),
      hive: _Hive(),
      mangayomi: _Bridge(),
      onOutcome: (_, _, error) => reported.add(error),
    );
    expect(_said(await repo.loadHome()), 'Request failed with status code 403');
    expect(reported.single, contains('403'));
  });

  group('signing in and up', () {
    AuthRepositoryImpl auth(int status, [String message = 'Xato']) =>
        AuthRepositoryImpl(
          AuthRemoteDataSource(dio: _answers(status, message)),
          _Hive(),
        );

    test('a wrong password is not "please log in"', () async {
      expect(_said(await auth(401).login('a', 'b')), 'auth.error_credentials');
    });

    test('register says which of the two is taken', () async {
      Future<String> register(String message) async => _said(
        await auth(
          409,
          message,
        ).requestRegisterOtp(username: 'u', email: 'e', password: 'p'),
      );
      expect(await register('Bu email band'), 'auth.error_email_taken');
      expect(await register('Bu username band'), 'auth.error_username_taken');
    });

    test('codes', () async {
      Future<String> verify(int status) async => _said(
        await auth(status).verifyRegisterOtp(email: 'e', code: '123456'),
      );
      expect(await verify(400), 'auth.error_code');
      expect(await verify(429), 'auth.error_code_tries');
      expect(
        _said(await auth(404).resendRegisterOtp('e')),
        'auth.error_signup_gone',
      );
    });
  });

  test('a second report of the same thing says so', () async {
    final repo = ReportsRepositoryImpl(
      ReportsDataSource(dio: _answers(409, 'Bu obyekt uchun shikoyat')),
    );
    expect(
      _said(
        await repo.submit(
          const ReportPayload(
            targetType: 'comment',
            targetId: '1',
            reason: 'spam',
          ),
        ),
      ),
      'reports.error_already',
    );
  });
}
