import 'package:soplay/core/di/injection.dart';
import 'package:soplay/features/download/domain/entities/download_request.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';

/// The picture to draw for [item]: the one saved with its download, which needs
/// no network, or the address its source gave.
String? historyPicture(HistoryItem item) {
  if (getIt.isRegistered<GetDownloadsUseCase>()) {
    final downloads = getIt<GetDownloadsUseCase>();
    final saved = downloads.byId(
      DownloadRequest.videoId(
        contentUrl: item.contentUrl,
        episodeNumber: item.episodeNumber,
      ),
    );
    final path = saved == null ? null : downloads.thumbnailOf(saved);
    if (path != null) return path;
  }
  return item.thumbnail;
}
