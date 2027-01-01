import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/deeplink/deeplink_links.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/system/share_sheet.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/trivia/domain/entities/challenge_entity.dart';
import 'package:soplay/features/trivia/domain/usecases/create_challenge_usecase.dart';
import 'package:soplay/features/trivia/presentation/trivia_args.dart';

/// Makes a challenge and opens the share sheet with its link. [roundId] gives
/// the friend the very clips just played; without it the server picks new ones
/// for the actor.
Future<void> shareChallenge(
  BuildContext context, {
  required int? actorId,
  required String? kind,
  required String? actorName,
  String? roundId,
}) async {
  final result = await getIt<CreateChallengeUseCase>()(
    mode: kFanTestMode,
    actorId: actorId,
    kind: kind,
    roundId: roundId,
  );
  if (!context.mounted) return;
  switch (result) {
    case Success<ChallengeEntity>(:final value):
      final words = actorName == null || actorName.isEmpty
          ? 'trivia.challenge_text'.tr()
          : 'trivia.challenge_share_text'.tr(namedArgs: {'name': actorName});
      await ShareSheet.of(context).text('$words\n${challengeLink(value.code)}');
    case Failure<ChallengeEntity>(:final error):
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppColors.surface,
        ),
      );
  }
}
