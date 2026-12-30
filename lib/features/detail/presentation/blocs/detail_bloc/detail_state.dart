part of 'detail_bloc.dart';

abstract class DetailState {
  const DetailState();
}

class DetailInitial extends DetailState {
  const DetailInitial();
}

class DetailLoading extends DetailState {
  const DetailLoading();
}

class DetailLoaded extends DetailState {
  final DetailEntity detail;

  /// Set when the title was opened from a catalogue and this is the source
  /// that was found for it. The page names it under Play.
  final CatalogueLink? via;

  /// The source search is still running, so a null [via] does not yet mean
  /// there is no source.
  ///
  /// The page renders the catalogue's own record as soon as it has it rather
  /// than waiting for both, which is what makes this state exist at all. Without
  /// it, "nothing found" and "still looking" are the same page — so every
  /// catalogue title would show a Find a source button for a second or two and
  /// then replace it with Play.
  final bool resolving;

  /// Built from the copy saved with the downloads, because the source could
  /// not be reached.
  final bool offline;

  /// Why the finished search left [via] null.
  final CatalogueMiss? miss;

  /// [via] is remembered for this title, rather than a weak match that may
  /// be another one.
  final bool settled;

  /// The catalogue's own page, which My List and follows go by while [via]
  /// is not [settled].
  final DetailEntity? filedAs;

  /// Why a silent reload brought nothing. What was on screen stays.
  final String? reloadError;

  const DetailLoaded(
    this.detail, {
    this.via,
    this.resolving = false,
    this.offline = false,
    this.miss,
    this.settled = false,
    this.filedAs,
    this.reloadError,
  });

  /// The same page, with a new search out or the last reload failed.
  DetailLoaded _again({bool resolving = false, String? reloadError}) =>
      DetailLoaded(
        detail,
        via: via,
        resolving: resolving,
        offline: offline,
        miss: resolving ? null : miss,
        settled: settled,
        filedAs: filedAs,
        reloadError: reloadError,
      );
}

class DetailError extends DetailState {
  final String message;

  /// The source that failed: on a catalogue title, the one found for it.
  final String? provider;
  const DetailError(this.message, {this.provider});
}
