import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart';

import 'package:soplay/core/system/app_dates.dart';

/// How long ago [at] was, in the viewer's language: "3 h ago" for the last
/// week, a date after that. Needs the translations above [context].
String ageText(BuildContext context, DateTime at, {DateTime? now}) {
  final age = (now ?? DateTime.now()).difference(at);
  if (age.inMinutes < 1) return 'time.now'.tr();
  if (age.inHours < 1) return 'time.minutes'.tr(args: ['${age.inMinutes}']);
  if (age.inDays < 1) return 'time.hours'.tr(args: ['${age.inHours}']);
  if (age.inDays < 7) return 'time.days'.tr(args: ['${age.inDays}']);
  return AppDates.short(context, at);
}
