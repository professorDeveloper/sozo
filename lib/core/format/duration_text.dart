import 'package:easy_localization/easy_localization.dart';
import 'package:soplay/core/format/film_length.dart';

/// A length of time in the viewer's language: "1h 12m", "24m", "2h".
String durationText(Duration duration) {
  final minutes = (duration.inSeconds / 60).ceil();
  final rest = minutes % 60;
  if (minutes < 60) return 'time.m'.tr(args: ['$minutes']);
  return rest == 0
      ? 'time.h'.tr(args: ['${minutes ~/ 60}'])
      : 'time.hm'.tr(args: ['${minutes ~/ 60}', '$rest']);
}

/// [durationText] of a length a source wrote its own way: "148 min",
/// "2h 28m". What cannot be read as one stays as it came.
String lengthText(String written) {
  final length = filmLength(written);
  return length == null ? written.trim() : durationText(length);
}
