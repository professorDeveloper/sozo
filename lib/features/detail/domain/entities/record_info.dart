/// What a catalogue knows about a title that a source does not.
///
/// A source's detail is what that site scraped: a title, a blurb, a poster.
/// A catalogue's is the record — AniList's or TMDB's: how it is rated, who
/// made it, what it cost, when the next episode lands. Present only on a page
/// that was built from a catalogue; null everywhere else, so nothing that
/// renders it has to guess whether the numbers are real.
///
/// [facts] is what the About tab shows, already worded: a label key and a
/// value. Each catalogue decides its own — a studio and a source for an anime,
/// a studio and a box office for a film — and the tab draws whatever it is
/// given. The typed fields are the few the header reads directly.
class RecordInfo {
  const RecordInfo({
    this.catalogueId,
    this.contentUrl,
    this.anilistId,
    this.malId,
    this.tmdbId,
    this.score,
    this.nextEpisode,
    this.nextSeason,
    this.nextAiringAt,
    this.nextAiringIsDateOnly = false,
    this.originalLanguage,
    this.isManga = false,
    this.facts = const [],
    this.tags = const [],
  });

  /// The title's own address in the catalogue, whichever source it plays from.
  final String? catalogueId;
  final String? contentUrl;

  final int? anilistId;
  final int? malId;
  final int? tmdbId;

  /// A manga or light novel: progress is chapters, and the anime-only
  /// tracker stays off the page.
  final bool isManga;

  /// Out of 10, one decimal.
  final double? score;
  final int? nextEpisode;
  final int? nextSeason;
  final DateTime? nextAiringAt;

  /// [nextAiringAt] is a calendar date and its midnight means nothing.
  final bool nextAiringIsDateOnly;

  /// ISO 639-1, when the catalogue says.
  final String? originalLanguage;
  final List<RecordFact> facts;
  final List<String> tags;

  /// The catalogue says it has yet to come out.
  bool get isUnreleased => facts.any(
    (f) =>
        f.labelKey == 'detail.about_status' &&
        _unreleased.contains('${f.raw}'.toUpperCase().replaceAll(' ', '_')),
  );

  /// The day it comes out, when that is known.
  DateTime? get premiere =>
      isUnreleased && nextEpisode == 1 && (nextSeason ?? 1) == 1
      ? nextAiringAt
      : null;

  static const _unreleased = {
    'NOT_YET_RELEASED',
    'RUMORED',
    'PLANNED',
    'IN_PRODUCTION',
    'POST_PRODUCTION',
  };
}

class RecordFact {
  const RecordFact(this.labelKey, this.value, {this.raw});

  final String labelKey;

  /// In English, and the fallback for a [raw] nobody has words for.
  final String value;

  /// What [value] was worded from: a catalogue's code, a count, an amount in
  /// dollars or an `AnilistRank`.
  final Object? raw;
}
