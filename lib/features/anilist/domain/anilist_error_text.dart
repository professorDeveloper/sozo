import 'package:easy_localization/easy_localization.dart';
import 'package:soplay/features/anilist/data/anilist_api.dart';

/// What to say when an AniList call failed: busy, switched off, or
/// [fallbackKey]. AniList's own sentences are English and stay in the log.
String anilistErrorText(Object error, String fallbackKey) {
  if (error is AnilistException) {
    if (error.rateLimited) return 'anilist.calendar_rate_limited'.tr();
    if (error.outage) return 'anilist.service_down'.tr();
  }
  return fallbackKey.tr();
}
