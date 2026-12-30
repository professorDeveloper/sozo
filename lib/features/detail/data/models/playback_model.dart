import 'package:soplay/core/js/js_value.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/detail/domain/entities/source_notice.dart';
import 'episode_model.dart';
import 'thumbnails_model.dart';
import 'video_source_model.dart';

class PlaybackModel extends PlaybackEntity {
  const PlaybackModel({
    required super.provider,
    required super.contentUrl,
    required super.isSerial,
    required super.episodes,
    required super.videoSources,
    required super.playerSrc,
    required super.headers,
    super.type,
    super.thumbnails,
    super.page,
    super.size,
    super.total,
    super.totalPages,
    super.sort,
    super.playable,
    super.notice,
  });

  factory PlaybackModel.fromJson(Map<String, dynamic> json) {
    final episodes = jsonMaps(
      json['episodes'],
    ).map(EpisodeModel.fromJson).toList();

    final videoSources = jsonMaps(
      json['videoSources'],
    ).map(VideoSourceModel.fromJson).toList();

    final src = json['playerSrc'] as String?;
    final typeRaw = json['type'] as String?;

    return PlaybackModel(
      provider: json['provider'] as String? ?? '',
      contentUrl: json['contentUrl'] as String? ?? '',
      isSerial: json['isSerial'] as bool? ?? false,
      episodes: episodes,
      videoSources: videoSources,
      playerSrc: src == null || src.isEmpty ? null : src,
      type: typeRaw == null || typeRaw.isEmpty ? null : typeRaw.toLowerCase(),
      headers: _parseHeaders(json['headers']),
      thumbnails: ThumbnailsModel.fromJson(json['thumbnails']),
      page: (json['page'] as num?)?.toInt() ?? 1,
      size: (json['size'] as num?)?.toInt() ?? 100,
      total: (json['total'] as num?)?.toInt() ?? episodes.length,
      // One page unless the source says otherwise, and it must stay that way:
      // this counts the pages the source will SERVE, and every on-device
      // source (CloudStream, Aniyomi, Mangayomi, the manga bridge) answers a
      // whole run in one call and ignores the page argument. Deriving a page
      // count from `total` here would have the episode list fetch page two,
      // receive the same two thousand episodes and append them to itself.
      // The list's range chips are derived from `total` and `size` instead —
      // see `_computeBlocks` in episodes_page.dart.
      totalPages: (json['totalPages'] as num?)?.toInt() ?? 1,
      sort: (json['sort'] as String?)?.toLowerCase() ?? 'asc',
      // A source that says nothing about playability is taken at its word that
      // there is nothing to say; only `false` means "do not start a player".
      playable: json['playable'] as bool? ?? true,
      // Two spellings for one fact. `noticeCode` is on every answer that
      // carries a notice; `playableReason` only on the ones that also set
      // `playable: false`, and it holds the same token — so either will do and
      // the first one present wins.
      notice:
          SourceNotice.read(json['noticeCode'] as String?) ??
          SourceNotice.read(json['playableReason'] as String?),
    );
  }

  /// Same playback with a different episode ordering.
  ///
  /// Sorting used to mutate `episodes` in place, which throws on any model
  /// built from a const list — and silently reorders a list another screen may
  /// still be holding. Returning a new model keeps sorting a pure operation.
  PlaybackModel copyWithEpisodes(
    List<EpisodeEntity> episodes, {
    int? page,
    int? size,
    int? total,
    int? totalPages,
    String? sort,
  }) => PlaybackModel(
    provider: provider,
    contentUrl: contentUrl,
    isSerial: isSerial,
    episodes: episodes,
    videoSources: videoSources,
    playerSrc: playerSrc,
    type: type,
    headers: headers,
    thumbnails: thumbnails,
    page: page ?? this.page,
    size: size ?? this.size,
    total: total ?? this.total,
    totalPages: totalPages ?? this.totalPages,
    sort: sort ?? this.sort,
    playable: playable,
    notice: notice,
  );

  static Map<String, String> _parseHeaders(dynamic raw) {
    if (raw is! Map) return const {};
    final out = <String, String>{};
    raw.forEach((k, v) {
      if (k is String && v != null) out[k] = v.toString();
    });
    return out;
  }
}
