/// A title that is really one episode, taken apart.
///
/// Some sources list every episode as a film of its own, "Tank Chair Episode
/// 12 [END]". No other source has anything by that name; they have the show.
({String title, int? episode}) splitEpisodeTitle(String raw) {
  final match = _episode.firstMatch(raw.trim());
  if (match == null) return (title: raw, episode: null);
  return (title: match[1]!, episode: int.parse(match[2] ?? match[3]!));
}

final RegExp _episode = RegExp(
  r'^(.+?)[\s:,–—-]+'
  r'(?:(?:episode|episodio|ep|eps|серия|серія)\.?\s*(\d{1,4})\b(?!\s*[-–]\s*\d)'
  r'|(\d{1,4})(?:-|\s)?(?:qism|серия|серія)(?!\p{L})).*$',
  caseSensitive: false,
  unicode: true,
);
