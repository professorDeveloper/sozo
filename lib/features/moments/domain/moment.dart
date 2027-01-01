/// A place in a film or an episode the viewer wants to come back to.
class Moment {
  const Moment({
    required this.id,
    required this.contentUrl,
    required this.provider,
    required this.title,
    required this.positionMs,
    required this.savedAt,
    this.durationMs = 0,
    this.thumbnail,
    this.episode,
    this.place,
  });

  final String id;
  final String contentUrl;
  final String provider;
  final String title;
  final String? thumbnail;

  /// The episode's own number in its run; null for a film.
  final int? episode;

  /// "S2 E5", for an episode of a run with more than one season.
  final String? place;
  final int positionMs;
  final int durationMs;
  final int savedAt;

  Duration get at => Duration(milliseconds: positionMs);

  double get progress =>
      durationMs > 0 ? (positionMs / durationMs).clamp(0.0, 1.0) : 0;

  /// The same scene, give or take a few seconds: pressed twice, or come back
  /// to and pressed again.
  bool isSamePlaceAs(Moment other) =>
      contentUrl == other.contentUrl &&
      episode == other.episode &&
      (positionMs - other.positionMs).abs() < 5000;

  Map<String, dynamic> toJson() => {
    'id': id,
    'url': contentUrl,
    'provider': provider,
    'title': title,
    'thumbnail': ?thumbnail,
    'episode': ?episode,
    'place': ?place,
    'at': positionMs,
    'of': durationMs,
    'saved': savedAt,
  };

  static Moment? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final url = raw['url'];
    final at = raw['at'];
    if (id is! String || url is! String || url.isEmpty || at is! int) {
      return null;
    }
    return Moment(
      id: id,
      contentUrl: url,
      provider: raw['provider'] as String? ?? '',
      title: raw['title'] as String? ?? '',
      thumbnail: raw['thumbnail'] as String?,
      episode: raw['episode'] as int?,
      place: raw['place'] as String?,
      positionMs: at,
      durationMs: raw['of'] as int? ?? 0,
      savedAt: raw['saved'] as int? ?? 0,
    );
  }
}

/// "42:17", or "1:02:09" past the hour.
String momentTime(Duration at) {
  final s = (at.inSeconds % 60).toString().padLeft(2, '0');
  final m = at.inMinutes % 60;
  return at.inHours > 0
      ? '${at.inHours}:${m.toString().padLeft(2, '0')}:$s'
      : '$m:$s';
}
