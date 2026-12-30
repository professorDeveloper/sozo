import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/episode_seasons.dart';

/// What a series can be asked to download without choosing episodes one by one.
class DownloadPicks {
  const DownloadPicks({
    this.next = const [],
    this.season = const [],
    this.seasonNumber,
    this.unwatched = const [],
  });

  /// The few to watch next.
  final List<EpisodeEntity> next;

  /// What is missing of the season being watched, when there are several.
  final List<EpisodeEntity> season;
  final int? seasonNumber;

  /// Everything not watched. Empty when only part of the run is known.
  final List<EpisodeEntity> unwatched;

  bool get isEmpty => next.isEmpty && season.isEmpty && unwatched.isEmpty;

  static const int nextCount = 5;

  /// [current] is the episode the main button is about, [here] what is on the
  /// device or on its way to it. A choice that comes to the same episodes as
  /// one above it is left out.
  factory DownloadPicks.of(
    List<EpisodeEntity> run, {
    required int? current,
    required Set<int> watched,
    required Set<int> here,
    required bool whole,
  }) {
    final wanted = [
      for (final e in run)
        if (!here.contains(e.episode)) e,
    ]..sort((a, b) => a.episode.compareTo(b.episode));
    bool unseen(EpisodeEntity e) =>
        e.episode == current || !watched.contains(e.episode);

    final next = [
      for (final e in wanted)
        if (e.episode >= (current ?? 0) && unseen(e)) e,
    ].take(nextCount).toList();

    final number = EpisodeSeasons.of(run).length < 2
        ? null
        : run.where((e) => e.episode == current).firstOrNull?.season;
    var season = [
      if (whole && number != null)
        for (final e in wanted)
          if (e.season == number) e,
    ];
    if (_same(season, next)) season = const [];

    var unwatched = [
      if (whole)
        for (final e in wanted)
          if (unseen(e)) e,
    ];
    if (_same(unwatched, next) || _same(unwatched, season)) {
      unwatched = const [];
    }

    return DownloadPicks(
      next: next,
      season: season,
      seasonNumber: number,
      unwatched: unwatched,
    );
  }

  static bool _same(List<EpisodeEntity> a, List<EpisodeEntity> b) =>
      a.length == b.length &&
      Iterable<int>.generate(
        a.length,
      ).every((i) => a[i].episode == b[i].episode);
}
