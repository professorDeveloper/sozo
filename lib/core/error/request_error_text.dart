import 'dart:io';

import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:soplay/core/edition/edition.dart';

/// What to tell a person about a request that failed.
///
/// The server's own sentences are Uzbek and written for developers, and Dio's
/// explain `validateStatus` in English, so neither is shown: the status
/// decides. [byStatus] names the translation key of a status that means
/// something of its own in one call.
String requestErrorText(Object error, {Map<int, String> byStatus = const {}}) {
  if (error is! DioException) {
    debugPrint('[request] $error');
    return 'errors.unknown'.tr();
  }
  if (error.error is NotInEdition) return 'edition.unavailable'.tr();
  final status = error.response?.statusCode;
  if (status == 403 && _accountBlocked(error.response?.data)) {
    return 'errors.account_blocked'.tr();
  }
  final key = byStatus[status] ?? _keyFor(status, error);
  return key.tr();
}

/// Only the refusal of a banned account carries a `reason`, null or not.
bool _accountBlocked(Object? body) => body is Map && body.containsKey('reason');

String _keyFor(int? status, DioException error) => switch (status) {
  null => switch (error.type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout => 'errors.timeout',
    DioExceptionType.connectionError ||
    DioExceptionType.badCertificate => 'errors.network',
    _ => error.error is IOException ? 'errors.network' : 'errors.unknown',
  },
  401 => 'errors.unauthorized',
  404 => 'errors.not_found',
  429 => 'social.error_rate_limited',
  >= 500 => 'errors.server',
  _ => 'errors.unknown',
};
