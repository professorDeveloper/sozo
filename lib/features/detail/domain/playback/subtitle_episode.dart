import 'package:soplay/features/detail/domain/entities/episode_entity.dart';

/// Which season and episode subtitles are looked for and shared under. The
/// services number episodes within their season, a source that lists several
/// seasons in one run does not: its S2E1 is the eleventh of the run.
typedef SubtitleEpisode = ({int? season, int? episode});

/// Season markers the providers put in episode labels and titles. Searching
/// without a season returns S03E05 subtitles while S01E05 is playing — a large
/// constant desync.
final RegExp _seasonPattern = RegExp(
  r'(?:\bs\s*(\d{1,2})\s*[.\-_ ]?\s*e\s*\d{1,3}\b)'
  r'|(?:\b(?:season|сезон|сезона|fasl|mavsum)\s*[:.\-]?\s*(\d{1,2})\b)'
  r'|(?:\b(\d{1,2})\s*[-\s]?\s*(?:fasl|mavsum|сезон)\b)',
  caseSensitive: false,
);

SubtitleEpisode subtitleEpisodeOf(EpisodeEntity ep, {required String title}) {
  final season = ep.season;
  if (season != null) {
    return (season: season, episode: ep.numberInSeason ?? ep.episode);
  }
  return (season: _seasonIn(ep.label) ?? _seasonIn(title), episode: ep.episode);
}

int? _seasonIn(String text) {
  final m = _seasonPattern.firstMatch(text);
  final n = int.tryParse(m?.group(1) ?? m?.group(2) ?? m?.group(3) ?? '');
  return n != null && n > 0 ? n : null;
}
