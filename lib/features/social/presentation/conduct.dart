import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/social/presentation/widgets/social_widgets.dart';

/// Asked once, before the first words somebody writes for others to read.
Future<bool> agreesToConduct(BuildContext context) async {
  if (!kStoreEdition) return true;
  final hive = getIt<HiveService>();
  if (hive.hasAgreedToConduct) return true;
  final agreed = await confirmSocial(
    context,
    title: 'edition.conduct_title'.tr(),
    body: 'edition.conduct'.tr(),
    confirm: 'edition.conduct_agree'.tr(),
  );
  if (agreed) await hive.agreeToConduct();
  return agreed;
}
