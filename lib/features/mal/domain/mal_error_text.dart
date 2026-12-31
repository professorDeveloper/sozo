import 'package:easy_localization/easy_localization.dart';
import 'package:soplay/features/mal/data/mal_constants.dart';

/// What to say when a MyAnimeList call failed: the connection ended, or
/// [fallbackKey]. MyAnimeList's own sentences are English and stay in the log.
String malErrorText(Object error, String fallbackKey) =>
    error is MalException && error.expired
    ? 'errors.link_expired'.tr(args: ['MyAnimeList'])
    : fallbackKey.tr();
