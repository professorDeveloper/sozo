import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/widgets/action_sheet.dart';
import 'package:soplay/features/reports/domain/entities/report_payload.dart';
import 'package:soplay/features/reports/presentation/widgets/report_sheet.dart';
import 'package:soplay/features/social/data/social_service.dart';
import 'package:soplay/features/social/domain/social_models.dart';
import 'package:soplay/features/social/presentation/pages/friends_page.dart';
import 'package:soplay/features/social/presentation/widgets/social_widgets.dart';
import 'package:soplay/features/watch_party/data/watch_party_service.dart';

/// Report or block somebody in the room, from what they wrote ([quote]) or
/// from the member strip. [hostActions] come first.
Future<void> showPartyPersonMenu(
  BuildContext context, {
  required WatchPartyService service,
  required SocialUser person,
  String? quote,
  List<SheetAction<VoidCallback>> hostActions = const [],
}) async {
  final picked = await showActionSheet<VoidCallback>(
    context,
    title: person.name.isEmpty ? '—' : person.name,
    actions: [
      ...hostActions,
      SheetAction(
        value: () => _report(context, person, quote),
        icon: Icons.flag_rounded,
        label: 'comments.report'.tr(),
      ),
      SheetAction(
        value: () => _block(context, service, person),
        icon: Icons.block_rounded,
        label: 'social.action_block'.tr(),
        iconColor: Colors.redAccent,
      ),
    ],
  );
  if (context.mounted) picked?.call();
}

Future<void> _report(
  BuildContext context,
  SocialUser person,
  String? quote,
) async {
  final sent = await showReportSheet(
    context,
    targetType: ReportTargetType.user,
    targetId: person.id,
    quote: quote,
  );
  if (sent && context.mounted) {
    showSocialSnack(context, 'comments.report_submitted'.tr());
  }
}

Future<void> _block(
  BuildContext context,
  WatchPartyService service,
  SocialUser person,
) async {
  if (!await confirmBlock(context, person)) return;
  try {
    await getIt<SocialService>().block(person.id);
    service.hideMessagesOf(person.id);
    if (context.mounted) {
      showSocialSnack(context, 'social.blocked_snack'.tr(args: [person.name]));
    }
  } catch (e) {
    if (context.mounted) showSocialSnack(context, socialErrorText(e));
  }
}
