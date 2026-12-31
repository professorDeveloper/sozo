import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'package:soplay/core/theme/app_colors.dart';

/// Batches this large ask first. Thirty episodes is several gigabytes and a
/// long time on mobile data.
const int kLargeBatch = 10;

/// Whether a large batch is meant. [range] names what it covers: a bare count
/// is the one thing that stays right when the selection is wrong.
Future<bool> confirmLargeBatch(
  BuildContext context, {
  required String range,
  required int count,
  bool reader = false,
}) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(
        (reader
                ? 'episodes.chapter_batch_title'
                : 'detail.download_batch_title')
            .tr(),
        style: const TextStyle(color: AppColors.textPrimary, fontSize: 17),
      ),
      content: Text(
        (reader ? 'episodes.chapter_batch_body' : 'detail.download_batch_body')
            .tr(namedArgs: {'range': range, 'count': '$count'}),
        style: const TextStyle(color: AppColors.textSecondary, height: 1.4),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(
            'general.cancel'.tr(),
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text('detail.download_action'.tr()),
        ),
      ],
    ),
  );
  return yes ?? false;
}
