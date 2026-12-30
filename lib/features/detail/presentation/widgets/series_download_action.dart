import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_action.dart';
import 'package:soplay/features/download/data/download_batch_queue.dart';

/// Download for a series: how far the episodes asked for have got, or the
/// button that asks which.
class SeriesDownloadAction extends StatelessWidget {
  const SeriesDownloadAction({
    super.key,
    required this.contentUrl,
    required this.onDownload,
  });

  final String contentUrl;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final batches = getIt<DownloadBatchQueue>();
    return ValueListenableBuilder(
      valueListenable: batches.revision,
      builder: (context, _, _) {
        final batch = batches.progressOf(contentUrl);
        if (batch == null) {
          return DetailAction(
            icon: Icons.download_rounded,
            label: 'detail.download_action'.tr(),
            onTap: onDownload,
          );
        }
        return DetailAction(
          iconWidget: SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(
              value: batch.total == 0 ? null : batch.done / batch.total,
              strokeWidth: 2.4,
              color: AppColors.textPrimary,
              backgroundColor: Colors.white.withValues(alpha: 0.2),
            ),
          ),
          label: '${batch.done} / ${batch.total}',
          onTap: onDownload,
        );
      },
    );
  }
}
