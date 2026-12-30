import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/manga/domain/entities/manga_pages_entity.dart';
import '../entities/detail_entity.dart';
import '../entities/media_resolve_entity.dart';
import '../entities/playback_entity.dart';

abstract class DetailRepository {
  /// [fresh] asks the source again instead of using an answer it gave a moment
  /// ago.
  Future<Result<DetailEntity>> getDetail(
    String contentUrl, {
    String? provider,
    bool fresh,
  });
  Future<Result<PlaybackEntity>> getEpisodes(
    String contentUrl, {
    int page,
    int size,
    String sort,
    String? provider,
    bool fresh,
  });
  Future<Result<MediaResolveEntity>> resolveMedia({
    required String ref,
    required String provider,
    String? lang,
  });

  Future<Result<MangaPagesEntity>> getPages({
    required String ref,
    required String provider,
  });
}
