import 'package:easy_localization/easy_localization.dart';

/// "S2 E5", the way history and the episode list write a place, in the
/// viewer's language. Anything else comes back as it is.
String episodePlaceText(String place) {
  final match = _place.firstMatch(place);
  return match == null
      ? place
      : 'recap.code_season_episode'.tr(args: [match[1]!, match[2]!]);
}

/// "34" for a chapter called "34", "Ch. 34" or "Chapter 34: Rain", null for a
/// name that says more or something else.
String? plainChapterNumber(String name) =>
    _chapter.firstMatch(name.trim())?.group(1);

final RegExp _chapter = RegExp(
  r'^(?:chapter|ch\.?)?\s*(\d+(?:\.\d+)?)(?=\s*(?:$|[–—:]|-\D))',
  caseSensitive: false,
);
final RegExp _place = RegExp(r'^S(\d+) E(\d+)$');
