import 'package:easy_localization/easy_localization.dart';
import 'package:soplay/features/cloudflare/cloudflare_solver.dart';
import 'package:soplay/features/detail/domain/playback/playback_fault.dart';

final RegExp _key = RegExp(r'^[a-z_]+(\.[a-z_]+)+$');

/// What to say about a load that failed with [raw]: a translation key in the
/// viewer's language, a lost connection as one, the source's words otherwise.
String loadErrorText(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return 'errors.unknown'.tr();
  if (_key.hasMatch(text)) return text.tr();
  if (isCloudflareError(text)) return text;
  final lower = text.toLowerCase();
  if (lower.contains('took longer than') ||
      lower.contains('timed out') ||
      lower.contains('timeoutexception')) {
    return 'errors.timeout'.tr();
  }
  if (lower.contains('socketexception') ||
      PlaybackFault.classify(text).kind == PlaybackFaultKind.network) {
    return 'errors.network'.tr();
  }
  return text;
}
