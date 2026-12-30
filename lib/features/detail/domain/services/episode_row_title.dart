import 'package:soplay/features/detail/domain/entities/episode_entity.dart';

/// Sources routinely name every entry "Episode 12" / "12-qism" / "Серия 12",
/// so the row read "12  Episode 12" — the same fact twice, in a list where
/// vertical space is the scarce thing. Anchored at both ends and required to
/// contain the episode's own number, so "Episode 12: Marineford" keeps its
/// title.
final RegExp _redundantEpisodeLabel = RegExp(
  // Two orders, because languages differ on which comes first:
  //   "Episode 12", "Серия 12", "حلقة 12"   — word then number
  //   "12-qism", "12-bo'lim", "12 серия"     — number then word
  r'^\s*(?:'
  r'(?:episode|episodio|ep|серия|серія|qism|bo[ʻ’\x27]?lim|فصل|حلقة)'
  r'\s*[.:\-]?\s*0*(\d+)'
  r'|'
  r'0*(\d+)\s*[.:\-]?\s*'
  r'(?:episode|episodio|ep|серия|серія|qism|bo[ʻ’\x27]?lim|فصل|حلقة)'
  r')\s*$',
  caseSensitive: false,
);

/// What the title line should say, or an empty string when the number column
/// has already said it.
///
/// Public only so a test can run the real thing. The rule had a test that
/// re-declared the regex and read the two capture groups correctly, while this
/// function read only the first and crashed on every label of the other shape
/// — a test of the rule cannot catch the implementation drifting from it.
///
/// [shown] is what the number column says, when that is not the episode's
/// number: a chapter goes by its own.
String episodeRowTitle(EpisodeEntity episode, {String? shown}) {
  final label = _withoutPlace(episode);
  if (label.isEmpty) return '';
  final said = shown ?? '${episode.numberInSeason ?? episode.episode}';
  if (int.tryParse(label) case final int bare when bare == int.tryParse(said)) {
    return '';
  }
  final match = _redundantEpisodeLabel.firstMatch(label);
  if (match == null) return label;
  // The pattern has two alternatives and therefore two groups: the number is
  // in the first when the word comes first ("Episode 12") and in the second
  // when it does not ("12-qism", "1 серия"). Only one of them can be set, so
  // reading group 1 with a `!` threw on every label of the second shape — and
  // it threw during build, which took the whole episode list down rather than
  // one row's title.
  final number = match.group(1) ?? match.group(2);
  return number != null && int.tryParse(number) == int.tryParse(said)
      ? ''
      : label;
}

final RegExp _place = RegExp(
  r'^S0*(\d+)\s*E0*(\d+)(?:\s*[·:.–—-]\s*|\s+|$)',
  caseSensitive: false,
);

/// "S1E1 · Pilot" without the place, when the place is this episode's own. A
/// show with one season has it nowhere but in the label.
String _withoutPlace(EpisodeEntity episode) {
  final label = episode.label.trim();
  final match = _place.firstMatch(label);
  if (match == null ||
      int.parse(match[1]!) != (episode.season ?? 1) ||
      int.parse(match[2]!) != (episode.numberInSeason ?? episode.episode)) {
    return label;
  }
  return label.substring(match.end).trim();
}
