import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:soplay/core/storage/hive_service.dart';

/// What a refresh attempt concluded, which is not the same question as
/// whether it produced a token.
///
/// Signing the session out deletes the account's history, lists, tracker links
/// and streak from the device — see `AuthBloc._onSessionExpired`, which does
/// that on purpose so the next person to pick the phone up cannot read them.
/// That is the right answer to "the server says this refresh token is dead"
/// and a catastrophic one to "we could not reach the server", and a bare
/// `catch (_) { return null; }` could not tell them apart.
enum RefreshOutcome {
  /// A new access token is saved and the request can be retried.
  refreshed,

  /// The server answered, and the answer was no. The session is over.
  rejected,

  /// Nobody answered: no connection, a timeout, a 5xx, a proxy, or a server
  /// too busy to look (429). Says nothing about whether the session is still
  /// good.
  unreachable,
}

/// Rotates the session's refresh token, one request at a time for the whole
/// app: the server takes each token once, so of two requests with the same
/// one the slower is told its session is dead.
class SessionRefresh {
  SessionRefresh._();

  static Future<(String?, RefreshOutcome)>? _running;

  static Future<(String?, RefreshOutcome)> run({
    required HiveService hive,
    required Dio dio,
    required String refreshToken,
  }) => _running ??= _perform(
    hive,
    dio,
    refreshToken,
  ).whenComplete(() => _running = null);

  static Future<(String?, RefreshOutcome)> _perform(
    HiveService hive,
    Dio dio,
    String refreshToken,
  ) async {
    const unreachable = (null, RefreshOutcome.unreachable);
    try {
      final response = await dio.post(
        refreshPathFor(refreshToken),
        data: {'refreshToken': refreshToken},
        options: Options(extra: const {AuthInterceptor._skipKey: true}),
      );
      // Signed out, or in as somebody else, while this was on its way.
      if (hive.getRefreshToken() != refreshToken) return unreachable;
      final data = response.data as Map<String, dynamic>;
      final newAccess = data['accessToken'] as String? ?? '';
      if (newAccess.isEmpty) return unreachable;
      await hive.saveTokens(
        accessToken: newAccess,
        refreshToken: data['refreshToken'] as String? ?? refreshToken,
      );
      return (newAccess, RefreshOutcome.refreshed);
    } on DioException catch (e) {
      final over =
          refusesSession(e.response) && hive.getRefreshToken() == refreshToken;
      return over ? (null, RefreshOutcome.rejected) : unreachable;
    } catch (_) {
      return unreachable;
    }
  }

  /// Whether [answer] to a refresh is the server turning the token down. A 403
  /// is also what Cloudflare blocks an address with; the server's own, a ban,
  /// is JSON with a message.
  @visibleForTesting
  static bool refusesSession(Response<dynamic>? answer) {
    final data = answer?.data;
    return switch (answer?.statusCode) {
      401 => true,
      400 || 403 => data is Map && data['message'] is String,
      _ => false,
    };
  }
}

class AuthInterceptor extends Interceptor {
  static const _skipKey = 'skipAuthInterceptor';
  static const _retriedKey = 'authRetried';

  final HiveService hiveService;
  final Dio dio;
  final VoidCallback? onSessionExpired;

  Future<void>? _expiring;

  AuthInterceptor({
    required this.hiveService,
    required this.dio,
    this.onSessionExpired,
  });

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (options.extra[_skipKey] == true) {
      handler.next(options);
      return;
    }
    final token = hiveService.getToken();
    if (token != null && token.isNotEmpty) {
      options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final request = err.requestOptions;
    final isRefreshCall =
        request.path.contains('/auth/refresh') ||
        request.path.contains('/auth/device/refresh');
    final alreadyRetried = request.extra[_retriedKey] == true;
    final isSkipped = request.extra[_skipKey] == true;

    if (err.response?.statusCode != 401 ||
        isRefreshCall ||
        alreadyRetried ||
        isSkipped) {
      handler.next(err);
      return;
    }

    final refreshToken = hiveService.getRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) {
      await _expireSession();
      handler.next(err);
      return;
    }

    final staleAuth = request.headers['Authorization'];
    final (newAccess, outcome) = await SessionRefresh.run(
      hive: hiveService,
      dio: dio,
      refreshToken: refreshToken,
    );
    if (newAccess == null) {
      // Our refresh may have failed only because another one already rotated
      // the refresh token and saved a fresh access token. Retry the request
      // with that instead.
      final current = hiveService.getToken();
      if (current != null &&
          current.isNotEmpty &&
          'Bearer $current' != staleAuth) {
        request.headers['Authorization'] = 'Bearer $current';
        request.extra[_retriedKey] = true;
        try {
          final retryResponse = await dio.fetch(request);
          handler.resolve(retryResponse);
        } on DioException catch (e) {
          handler.next(e);
        } catch (_) {
          handler.next(err);
        }
        return;
      }
      // Only a refusal ends the session. When nobody answered, the token we
      // hold may be perfectly good and the network simply is not there — so
      // the original 401 goes back to the caller and everything on the device
      // stays where it is, to be tried again on the next request.
      if (outcome == RefreshOutcome.rejected) await _expireSession();
      handler.next(err);
      return;
    }

    request.headers['Authorization'] = 'Bearer $newAccess';
    request.extra[_retriedKey] = true;

    try {
      final retryResponse = await dio.fetch(request);
      handler.resolve(retryResponse);
    } on DioException catch (e) {
      handler.next(e);
    } catch (_) {
      handler.next(err);
    }
  }

  Future<void> _expireSession() =>
      _expiring ??= _endSession().whenComplete(() => _expiring = null);

  /// Only where there was one: a guest's wrong password is a 401 too, and
  /// ending a session wipes what is on the device.
  Future<void> _endSession() async {
    final had = [hiveService.getToken(), hiveService.getRefreshToken()];
    if (had.every((token) => token == null || token.isEmpty)) return;
    await hiveService.clearAuth();
    onSessionExpired?.call();
  }
}

/// Where [refreshToken] is rotated.
String refreshPathFor(String refreshToken) => isDeviceRefreshToken(refreshToken)
    ? '/auth/device/refresh'
    : '/auth/refresh';

/// Whether [token] is a paired TV's refresh token, which carries a `sid` and
/// is only accepted by `/auth/device/refresh`.
bool isDeviceRefreshToken(String token) {
  final parts = token.split('.');
  if (parts.length != 3) return false;
  try {
    final payload = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    return payload is Map && payload['sid'] is String;
  } catch (_) {
    return false;
  }
}
