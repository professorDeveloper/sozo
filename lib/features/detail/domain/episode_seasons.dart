import 'package:soplay/features/detail/domain/entities/episode_entity.dart';

/// A run that a source lists as one, season after season.
///
/// A CloudStream series hands every season over in one list, each episode
/// numbered within its own season. The app tells episodes apart by number —
/// the download id, the history entry, the player's Next — so Lupin's five
/// seasons were five episode 1s, sorted in among each other ("Chapter 1",
/// "Chapter 6", "Chapter 1"…), and playing one marked the others watched.
abstract final class EpisodeSeasons {
  /// [episodes] with each one's season kept and its number made unique.
  ///
  /// When two seasons share a number the whole run is numbered 1, 2, 3… in
  /// season order — specials (season 0) last — and the source's own number
  /// moves to [EpisodeEntity.numberInSeason] and [EpisodeEntity.sourceNumber]
  /// (set only then). Season 1 keeps its numbers, so
  /// what was downloaded or watched of it before still lines up. A run whose
  /// seasons already number on (a second season starting at 13) keeps them,
  /// and only its numbers within the season are worked out.
  ///
  /// A list with fewer than two seasons comes back as it was, season dropped:
  /// "S1 E3" on a single-season show says nothing "3" does not.
  static List<EpisodeEntity> number(List<EpisodeEntity> episodes) {
    final seasons = {
      for (final e in episodes)
        if (e.season != null) e.season!,
    };
    if (seasons.length < 2) {
      if (!episodes.any((e) => e.season != null)) return episodes;
      return [for (final e in episodes) _with(e, e.episode, null, null)];
    }

    final indexed = [
      for (var i = 0; i < episodes.length; i++) (i, episodes[i]),
    ];
    indexed.sort((a, b) {
      var c = _seasonRank(a.$2.season).compareTo(_seasonRank(b.$2.season));
      if (c == 0) c = a.$2.episode.compareTo(b.$2.episode);
      if (c == 0) c = a.$1.compareTo(b.$1);
      return c;
    });

    final run = [for (final (_, e) in indexed) e];
    final seen = <int>{};
    final collide = episodes.any((e) => !seen.add(e.episode));
    final within = collide
        ? [for (final e in run) e.episode]
        : _withinSeasons(run);
    return [
      for (var i = 0; i < run.length; i++)
        _with(
          run[i],
          collide ? i + 1 : run[i].episode,
          run[i].season,
          within[i],
          sourceNumber: collide ? run[i].episode.toDouble() : null,
        ),
    ];
  }

  static final RegExp _place = RegExp(
    r'\bs(?:eason)?\s*0*(\d{1,3})\s*[·.,:\-]?\s*'
    r'e(?:p(?:isode)?)?\.?\s*0*(\d{1,4})\b',
    caseSensitive: false,
  );

  /// The season and episode a text names: "S2E1 · Pilot", "S2 E1".
  static ({int season, int number})? placeIn(String? text) {
    final match = text == null ? null : _place.firstMatch(text);
    if (match == null) return null;
    return (
      season: int.parse(match.group(1)!),
      number: int.parse(match.group(2)!),
    );
  }

  /// Each episode's number within its season, for a [run] numbered on through
  /// its seasons: what the labels say, or counted when a season starts right
  /// where the one before it stopped. Where neither is certain the number
  /// stays as the source wrote it.
  static List<int> _withinSeasons(List<EpisodeEntity> run) {
    final bySeason = <int?, List<EpisodeEntity>>{};
    for (final e in run) {
      (bySeason[e.season] ??= []).add(e);
    }
    final out = <int>[];
    int? before = 0;
    for (final MapEntry(key: season, value: list) in bySeason.entries) {
      final first = list.first.episode;
      final unbroken = list.last.episode - first == list.length - 1;
      final counted =
          season != null &&
          season > 0 &&
          unbroken &&
          before != null &&
          first == before + 1;
      final named = [
        for (final e in list)
          if (placeIn(e.label) case final p? when p.season == season) p.number,
      ];
      out.addAll(
        named.length == list.length
            ? named
            : [
                for (final e in list)
                  counted ? e.episode - first + 1 : e.episode,
              ],
      );
      before = counted ? list.last.episode : null;
    }
    return out;
  }

  /// The seasons in [episodes], in order, with how many episodes each has.
  static List<(int, int)> of(List<EpisodeEntity> episodes) {
    final counts = <int, int>{};
    for (final e in episodes) {
      final s = e.season;
      if (s != null) counts[s] = (counts[s] ?? 0) + 1;
    }
    final out = counts.entries.map((e) => (e.key, e.value)).toList()
      ..sort((a, b) => _seasonRank(a.$1).compareTo(_seasonRank(b.$1)));
    return out;
  }

  /// Seasons ascending, the specials after the last one, and an episode the
  /// source gave no season after everything.
  static int _seasonRank(int? season) => switch (season) {
    null => 1 << 30,
    0 => (1 << 30) - 1,
    final s => s,
  };

  static EpisodeEntity _with(
    EpisodeEntity e,
    int episode,
    int? season,
    int? numberInSeason, {
    double? sourceNumber,
  }) => EpisodeEntity(
    episode: episode,
    label: e.label,
    mediaRef: e.mediaRef,
    availableLangs: e.availableLangs,
    hasSub: e.hasSub,
    hasDub: e.hasDub,
    image: e.image,
    airdate: e.airdate,
    runtime: e.runtime,
    overview: e.overview,
    webUrl: e.webUrl,
    scanlator: e.scanlator,
    season: season,
    numberInSeason: numberInSeason,
    sourceNumber: sourceNumber ?? e.sourceNumber,
  );
}
