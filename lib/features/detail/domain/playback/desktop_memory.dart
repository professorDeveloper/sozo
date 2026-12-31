import 'package:soplay/core/player/quality_preference.dart';
import 'package:soplay/core/subtitles/subtitle_auto_translate.dart';

/// What the computer keeps of a choice made in one film for the next one.
abstract final class DesktopMemory {
  static const String subtitlesOff = 'off';

  /// A track's language as it is stored: "rus", "Русский" and "ru-RU" are one.
  static String? languageKey(String? language, [String? title]) {
    for (final text in [language, title]) {
      if (text == null || text.trim().isEmpty) continue;
      final key = SubtitleAutoTranslate.languageOf(text);
      if (key.isNotEmpty) return key;
    }
    return null;
  }

  /// The standing setting that says the same as a picked [height]: the nearest
  /// one the settings offer that is not higher.
  static int standingQuality(int height) {
    if (height <= 0) return QualityPreference.auto;
    final heights = QualityPreference.choices.where((h) => h > 0).toList()
      ..sort();
    return heights.lastWhere((h) => h <= height, orElse: () => heights.first);
  }

  /// Whether starting at [at] is worth telling: under half a minute in, it is
  /// the beginning as far as anyone remembers.
  static bool tellsResume(Duration at) => at >= const Duration(seconds: 30);
}
