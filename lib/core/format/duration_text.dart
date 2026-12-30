import 'package:easy_localization/easy_localization.dart';

/// How long something still takes, in the viewer's language: "1h 12m", "24m".
String durationText(Duration duration) {
  final minutes = (duration.inSeconds / 60).ceil();
  return minutes < 60
      ? 'time.m'.tr(args: ['$minutes'])
      : 'time.hm'.tr(args: ['${minutes ~/ 60}', '${minutes % 60}']);
}
