import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:soplay/core/edition/edition.dart';

/// The last gate to our server: a path this build has no use for never leaves
/// the phone, whatever asked for it.
class EditionInterceptor extends Interceptor {
  EditionInterceptor({this.edition = Edition.app});

  final Edition edition;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (edition.full || _allowed(options)) {
      handler.next(options);
      return;
    }
    handler.reject(
      DioException(
        requestOptions: options,
        type: DioExceptionType.cancel,
        error: const NotInEdition(),
        message: 'edition.unavailable'.tr(),
      ),
    );
  }

  bool _allowed(RequestOptions options) {
    final uri = Uri.tryParse(options.path);
    if (uri == null || uri.hasAuthority || uri.pathSegments.contains('..')) {
      return false;
    }
    return edition.allowsApi(uri.path);
  }
}
