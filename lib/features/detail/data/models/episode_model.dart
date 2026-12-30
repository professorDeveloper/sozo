import 'package:soplay/features/detail/domain/entities/episode_entity.dart';

class EpisodeModel extends EpisodeEntity {
  const EpisodeModel({
    required super.episode,
    required super.label,
    required super.mediaRef,
    super.availableLangs,
    super.hasSub,
    super.hasDub,
    super.image,
    super.airdate,
    super.runtime,
    super.overview,
    super.webUrl,
    super.scanlator,
    super.season,
    super.numberInSeason,
    super.sourceNumber,
  });

  factory EpisodeModel.fromJson(Map<String, dynamic> json) => EpisodeModel(
    episode: (json['episode'] as num?)?.toInt() ?? 0,
    label: json['label'] as String? ?? '',
    mediaRef: json['mediaRef'] as String? ?? '',
    availableLangs: _parseLangs(json['availableLangs']),
    hasSub: json['hasSub'] as bool?,
    hasDub: json['hasDub'] as bool?,
    image: _stringOrNull(json['image']),
    airdate: _stringOrNull(json['airdate']),
    runtime: _stringOrNull(json['runtime']),
    overview: _stringOrNull(json['overview']),
    webUrl: _stringOrNull(json['webUrl']),
    scanlator: _stringOrNull(json['scanlator']),
    season: (json['season'] as num?)?.toInt(),
    sourceNumber: _chapterNumber(json['number']),
  );

  /// Rounded, because a host holds 10.1 as a float.
  static double? _chapterNumber(dynamic raw) =>
      raw is num && raw.isFinite ? (raw * 1000).round() / 1000 : null;

  static List<String> _parseLangs(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<String>()
        .map((e) => e.toLowerCase())
        .toList(growable: false);
  }

  static String? _stringOrNull(dynamic raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
