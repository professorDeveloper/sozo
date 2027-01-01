// A session ends when the server says so, and not when it is busy, blocked or
// out of reach: ending one wipes the account's history from the device.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/network/auth_interceptor.dart';
import 'package:soplay/core/network/token_refresher.dart';
import 'package:soplay/core/storage/hive_service.dart';

ResponseBody _json(int code, Object body) => ResponseBody.fromString(
  jsonEncode(body),
  code,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

ResponseBody _page(int code) => ResponseBody.fromString(
  '<html>Attention Required! | Cloudflare</html>',
  code,
  headers: {
    Headers.contentTypeHeader: ['text/html'],
  },
);

/// Takes the access token `new`, and answers a refresh with [refresh].
class _Server implements HttpClientAdapter {
  late FutureOr<ResponseBody> Function() refresh;
  int refreshes = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.endsWith('/auth/refresh')) {
      refreshes++;
      return refresh();
    }
    return options.headers['Authorization'] == 'Bearer new'
        ? _json(200, {'ok': true})
        : _json(401, {'message': 'Wrong', 'code': 'TOKEN_INVALID'});
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Server server;
  late Dio dio;
  late HiveService hive;
  late int ended;

  setUp(() async {
    for (final box in [AppConstants.authBox, AppConstants.settingsBox]) {
      await Hive.openBox(box, bytes: Uint8List(0));
    }
    hive = HiveService();
    await hive.saveTokens(accessToken: 'old', refreshToken: 'r1');
    server = _Server();
    ended = 0;
    dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..httpClientAdapter = server;
    dio.interceptors.add(
      AuthInterceptor(
        hiveService: hive,
        dio: dio,
        onSessionExpired: () => ended++,
      ),
    );
  });

  tearDown(Hive.close);

  Future<int?> ask([String path = '/auth/profile']) async {
    try {
      return (await dio.get<Object?>(path)).statusCode;
    } on DioException catch (e) {
      return e.response?.statusCode;
    }
  }

  final unheard = <String, FutureOr<ResponseBody> Function()>{
    'too many from this address': () => _json(429, {'message': 'Slow down'}),
    'a timeout on the way': () => _json(408, {'message': 'Timeout'}),
    'Cloudflare blocking the address': () => _page(403),
    'Cloudflare refusing the request': () => _page(400),
    'a server that is down': () => _json(503, {'message': 'Busy'}),
    'a page instead of an answer': () => _page(200),
    'an answer without a token': () => _json(200, {'message': 'ok'}),
    'no network': () => throw DioException.connectionError(
      requestOptions: RequestOptions(),
      reason: 'none',
    ),
  };
  for (final MapEntry(key: what, value: answer) in unheard.entries) {
    test('$what does not end the session', () async {
      server.refresh = answer;
      expect(await ask(), 401);
      expect(ended, 0);
      expect(hive.getToken(), 'old');
      expect(hive.getRefreshToken(), 'r1');

      server.refresh = () =>
          _json(200, {'accessToken': 'new', 'refreshToken': 'r2'});
      expect(await ask(), 200);
      expect(hive.getRefreshToken(), 'r2');
    });
  }

  final refusals = <String, ResponseBody Function()>{
    'a dead token': () => _json(401, {'message': 'Refresh token mos emas'}),
    'a request it cannot read': () => _json(400, {'message': 'majburiy'}),
    'a ban': () => _json(403, {'message': 'Hisob bloklangan'}),
  };
  for (final MapEntry(key: what, value: answer) in refusals.entries) {
    test('$what ends it, once for everybody who was waiting', () async {
      server.refresh = answer;
      await Future.wait([ask(), ask('/auth/history'), ask('/follows')]);
      expect(ended, 1);
      expect(server.refreshes, 1);
      expect(hive.getToken(), isNull);
      expect(hive.getRefreshToken(), isNull);
    });
  }

  test('a guest who mistypes a password has no session to end', () async {
    await hive.clearAuth();
    expect(await ask('/auth/login'), 401);
    expect(ended, 0);
    expect(server.refreshes, 0);
  });

  test('the socket and a request never spend the same token twice', () async {
    final answer = Completer<ResponseBody>();
    server.refresh = () => answer.future;
    final bare = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..httpClientAdapter = server;
    final socket = TokenRefresher(hive, dio: bare).ensureFresh(force: true);
    final request = ask();
    await pumpEventQueue();
    answer.complete(_json(200, {'accessToken': 'new', 'refreshToken': 'r2'}));
    expect(await socket, 'new');
    expect(await request, 200);
    expect(server.refreshes, 1);
  });

  test('signed out while a refresh was on its way, it stays so', () async {
    final answer = Completer<ResponseBody>();
    server.refresh = () => answer.future;
    final request = ask();
    await pumpEventQueue();
    await hive.clearAuth();
    answer.complete(_json(200, {'accessToken': 'new', 'refreshToken': 'r2'}));
    expect(await request, 401);
    expect(hive.getToken(), isNull);
  });
}
