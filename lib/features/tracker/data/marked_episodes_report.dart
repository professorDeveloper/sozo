import 'package:soplay/features/anilist/data/anilist_tracker.dart';
import 'package:soplay/features/detail/data/watched_episodes.dart';
import 'package:soplay/features/mal/data/mal_tracker.dart';
import 'package:soplay/features/trakt/data/trakt_tracker.dart';

/// Tells the connected trackers about episodes marked watched by hand.
///
/// AniList and MyAnimeList keep one number per title, so they hear the
/// furthest episode once, through the same call the player makes. Trakt keeps
/// every episode and gets them in one request.
Future<void> reportMarkedEpisodes(
  EpisodeRun run,
  List<int> episodes, {
  required bool incognito,
  required AnilistTracker anilist,
  required MalTracker mal,
  required TraktTracker trakt,
}) async {
  if (incognito || episodes.isEmpty || run.contentUrl.trim().isEmpty) return;
  final furthest = episodes.last;
  await Future.wait<Object?>([
    if (anilist.isConnected)
      anilist
          .reportEpisode(
            provider: run.provider,
            contentUrl: run.contentUrl,
            title: run.title,
            episodeNumber: furthest,
          )
          .catchError((Object _) => null),
    if (mal.isConnected)
      mal
          .reportEpisode(
            provider: run.provider,
            contentUrl: run.contentUrl,
            title: run.title,
            episodeNumber: furthest,
          )
          .catchError((Object _) => null),
    if (trakt.isConnected)
      trakt
          .addWatched(
            provider: run.provider,
            contentUrl: run.contentUrl,
            title: run.title,
            episodes: episodes,
          )
          .catchError((Object _) => false),
  ]);
}
