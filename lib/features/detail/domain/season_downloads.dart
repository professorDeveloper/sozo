import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/download/domain/entities/download_item.dart';
import 'package:soplay/features/download/domain/entities/download_request.dart';
import 'package:soplay/features/download/domain/offline_relink.dart';

/// Moves the downloads of a run with seasons to the numbers its episodes have
/// now. One saved while every season started at 1 is filed as episode 4,
/// whichever season it came from; its label says which.
List<RelinkMove> seasonDownloadMoves(
  String contentUrl,
  List<EpisodeEntity> episodes,
  DownloadItem? Function(String id) byId,
) {
  final moved = [
    for (final e in episodes)
      if (e.numberInSeason != null && e.numberInSeason != e.episode) e,
  ]..sort((a, b) => b.numberInSeason!.compareTo(a.numberInSeason!));
  if (moved.isEmpty) return const [];

  final labels = <String, int>{};
  for (final e in episodes) {
    labels[e.label.trim()] = (labels[e.label.trim()] ?? 0) + 1;
  }
  String idOf(int number) =>
      DownloadRequest.videoId(contentUrl: contentUrl, episodeNumber: number);

  final moves = <RelinkMove>[];
  for (final e in moved) {
    final label = e.label.trim();
    if (label.isEmpty || labels[label] != 1) continue;
    final item = byId(idOf(e.numberInSeason!));
    if (item == null || item.episodeLabel?.trim() != label) continue;
    moves.add(
      RelinkMove(
        item,
        item.rekeyed(
          id: idOf(e.episode),
          contentUrl: contentUrl,
          provider: item.provider,
          episodeNumber: e.episode,
        ),
      ),
    );
  }
  return moves;
}
