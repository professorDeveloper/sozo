import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_action.dart';
import 'package:soplay/features/download/domain/entities/download_item.dart';
import 'package:soplay/features/download/domain/entities/download_request.dart';
import 'package:soplay/features/download/domain/entities/download_status.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';

/// Download for a film: what has become of the one that was asked for, or the
/// button that asks.
class FilmDownloadAction extends StatelessWidget {
  const FilmDownloadAction({
    super.key,
    required this.contentUrl,
    required this.onDownload,
    this.preparing,
    this.onCancel,
  });

  final String contentUrl;
  final VoidCallback onDownload;

  /// The film's file is being looked for, before the quality is asked.
  final ValueListenable<bool>? preparing;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final downloads = getIt<GetDownloadsUseCase>();
    return ListenableBuilder(
      listenable: Listenable.merge([downloads.revision, preparing]),
      builder: (context, _) {
        if (preparing?.value ?? false) return _Preparing(onCancel: onCancel);
        final item = downloads.byId(
          DownloadRequest.videoId(contentUrl: contentUrl),
        );
        void open() => context.push('/downloads');
        void openQueue() => context.push('/downloads?view=files');
        return switch (item?.status) {
          DownloadStatus.pending || DownloadStatus.downloading => DetailAction(
            iconWidget: _Ring(item: item!),
            label: item.status == DownloadStatus.pending
                ? 'downloads.pending'.tr()
                : 'downloads.downloading'.tr(),
            onTap: openQueue,
          ),
          DownloadStatus.paused => DetailAction(
            icon: Icons.pause_rounded,
            label: 'downloads.paused'.tr(),
            onTap: openQueue,
          ),
          DownloadStatus.failed when !item!.wasCancelled => DetailAction(
            icon: Icons.error_outline_rounded,
            label: 'downloads.failed'.tr(),
            onTap: openQueue,
          ),
          // The row alone can outlive its file.
          DownloadStatus.completed
              when downloads.localVideo(contentUrl: contentUrl) != null =>
            DetailAction(
              icon: Icons.download_done_rounded,
              label: 'downloads.downloaded'.tr(),
              onTap: open,
            ),
          _ => DetailAction(
            icon: Icons.download_rounded,
            label: 'detail.download_action'.tr(),
            onTap: onDownload,
          ),
        };
      },
    );
  }
}

class _Ring extends StatelessWidget {
  const _Ring({required this.item});

  final DownloadItem item;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 22,
    child: CircularProgressIndicator(
      value: item.status == DownloadStatus.pending ? 0 : item.progress,
      strokeWidth: 2.4,
      color: AppColors.textPrimary,
      backgroundColor: Colors.white.withValues(alpha: 0.2),
    ),
  );
}

/// Busy, and a Cancel once it is taking long.
class _Preparing extends StatefulWidget {
  const _Preparing({this.onCancel});

  final VoidCallback? onCancel;

  @override
  State<_Preparing> createState() => _PreparingState();
}

class _PreparingState extends State<_Preparing> {
  Timer? _timer;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cancel = _slow ? widget.onCancel : null;
    return DetailAction(
      iconWidget: Stack(
        alignment: Alignment.center,
        children: [
          const SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: AppColors.textPrimary,
            ),
          ),
          if (cancel != null)
            const Icon(
              Icons.close_rounded,
              size: 14,
              color: AppColors.textPrimary,
            ),
        ],
      ),
      label: cancel == null
          ? 'detail.download_action'.tr()
          : 'general.cancel'.tr(),
      onTap: cancel ?? () {},
    );
  }
}
