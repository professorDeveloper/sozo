import 'package:soplay/core/di/injection.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/entities/player_args.dart';
import 'package:soplay/features/download/domain/entities/download_item.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/home/domain/continue_watching.dart';

/// What opens a finished film or episode where it was left, or null when its
/// file is gone.
///
/// An episode opens with its downloaded siblings as the run, so next and
/// previous step through what is on disk.
PlayerArgs? downloadPlayerArgs(DownloadItem item) {
  final downloads = getIt<GetDownloadsUseCase>();
  final path = downloads.pathOf(item);
  if (path == null) return null;

  final number = item.isSerial ? item.episodeNumber : null;
  final run = [
    if (number != null && item.contentUrl.isNotEmpty)
      for (final d in downloads.completedOf(item.groupKey))
        if (!d.isManga && d.episodeNumber != null) d,
  ];
  final index = run.indexWhere((d) => d.id == item.id);
  final alone = index < 0;
  return PlayerArgs(
    // The series title alone: history and the trackers key on it, and the
    // player adds the episode itself.
    title: item.title,
    provider: item.provider,
    headers: const {},
    contentUrl: item.contentUrl,
    // The address, never the file: the player hands it to the history of every
    // device, to a cast and to a party.
    thumbnail: item.thumbnailUrl,
    episodes: [
      if (!alone)
        for (final d in run)
          EpisodeEntity(
            episode: d.episodeNumber!,
            label: d.episodeLabel ?? '',
            mediaRef: '',
          ),
    ],
    initialEpisodeIndex: alone ? 0 : index,
    resumePosition: _leftAt(item.contentUrl, number),
    movieUrl: !alone
        ? null
        : item.isHls
        ? Uri.file(path).toString()
        : path,
    type: alone && item.isHls ? 'hls' : null,
    showDownloadAction: false,
    // Recorded as the episode it is, not as a film under the series url.
    offlineEpisodeNumber: alone ? number : null,
    offlineEpisodeLabel: alone && number != null ? item.episodeLabel : null,
  );
}

Duration _leftAt(String contentUrl, int? number) {
  if (contentUrl.isEmpty) return Duration.zero;
  final row = getIt<HistoryService>().get(contentUrl, episodeNumber: number);
  // `get` falls back to the title's own row, which may be another episode.
  if (row == null || row.episodeNumber != number || isOver(row)) {
    return Duration.zero;
  }
  return Duration(milliseconds: row.positionMs);
}
