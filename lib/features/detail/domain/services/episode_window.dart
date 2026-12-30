import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/detail/domain/episode_blocks.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';

/// The block of a long run that [episode] is in, when the part of it in
/// [playback] is another one. Null when there is no such block, or the source
/// did not give it.
Future<List<EpisodeEntity>?> episodesAround(
  int episode,
  PlaybackEntity playback, {
  required GetEpisodesUseCase source,
  required String contentUrl,
  required String provider,
}) async {
  final loaded = playback.episodes;
  if (loaded.isEmpty ||
      loaded.length >= playback.total ||
      loaded.any((e) => e.episode == episode)) {
    return null;
  }
  final block = blockContaining(
    episode,
    total: playback.total,
    size: playback.size,
    descending: false,
    firstNumber: loaded.first.episode,
  );
  if (block == null) return null;
  final result = await source(
    contentUrl,
    page: block.page,
    size: playback.size,
    provider: provider,
  );
  if (result is! Success<PlaybackEntity>) return null;
  final found = result.value.episodes;
  return found.any((e) => e.episode == episode) ? found : null;
}
