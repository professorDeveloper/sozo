import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/content/rating_text.dart';
import 'package:soplay/core/format/duration_text.dart';
import 'package:soplay/core/format/episode_place.dart';
import 'package:soplay/core/localization/borrowed_localizations.dart'
    show kBorrowedLanguages;
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/detail/presentation/widgets/fact_text.dart'
    show genreText;
import 'package:soplay/features/home/domain/continue_watching.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/presentation/section_label_text.dart';
import 'package:soplay/features/tonight/domain/tonight_candidate.dart';

/// The one line that says why [title] is here.
String tonightReasonText(
  BuildContext context,
  TonightCandidate title, {
  DateTime? now,
}) => switch (title.reason) {
  StoppedReason(:final entry) => _stoppedText(entry),
  SavedReason(since: null) => 'tonight.reason_saved'.tr(),
  SavedReason(since: final since?) => _sinceText(
    context.locale.toString(),
    since,
    now ?? DateTime.now(),
  ),
  WatchLaterReason() => 'tonight.reason_later'.tr(),
  LikeReason(title: final finished) => 'tonight.reason_like'.tr(
    namedArgs: {'title': finished},
  ),
  OnDeviceReason() => 'tonight.reason_device'.tr(),
  GenreReason(:final genre) =>
    title.wellRated
        ? 'tonight.reason_genre_top'.tr(namedArgs: {'genre': genreText(genre)})
        : 'tonight.reason_from'.tr(namedArgs: {'name': genreText(genre)}),
  RailReason(:final rail) => 'tonight.reason_from'.tr(
    namedArgs: {'name': sectionLabelText(rail)},
  ),
};

IconData tonightReasonIcon(TonightReason reason) => switch (reason) {
  StoppedReason() => Icons.play_circle_outline_rounded,
  SavedReason() => Icons.bookmark_rounded,
  WatchLaterReason() => Icons.watch_later_rounded,
  LikeReason() => Icons.favorite_rounded,
  OnDeviceReason() => Icons.download_done_rounded,
  GenreReason() || RailReason() => Icons.star_rounded,
};

String _stoppedText(ContinueEntry entry) {
  final item = entry.item;
  if (item.isSerial && entry.episode != null && !isOneFilm(item)) {
    final place = switch (entry.place) {
      final place? => episodePlaceText(place),
      null => 'home.ep_number'.tr(args: ['${entry.episode}']),
    };
    return (entry.isUpNext ? 'tonight.reason_next' : 'tonight.reason_stopped')
        .tr(namedArgs: {'place': place});
  }
  final left = entry.left;
  return left == null
      ? 'tonight.reason_unfinished'.tr()
      : 'tonight.reason_left'.tr(namedArgs: {'time': durationText(left)});
}

String _sinceText(String locale, DateTime since, DateTime now) {
  // MONTHS and not the 'MMMM' skeleton, which names a month standing alone:
  // «с ноябрь».
  final months = DateFormat(null, locale).dateSymbols.MONTHS;
  if (kBorrowedLanguages.contains(locale) && months.first == 'January') {
    return 'tonight.reason_since'.tr(
      namedArgs: {'month': '${since.month}/${since.year}'},
    );
  }
  final month = months[since.month - 1];
  // A month alone means the last one of that name.
  return now.difference(since).inDays < 330
      ? 'tonight.reason_since'.tr(namedArgs: {'month': month})
      : 'tonight.reason_since_year'.tr(
          namedArgs: {'month': month, 'year': '${since.year}'},
        );
}

String tonightFacts(TonightCandidate title) => [
  if ((title.movie.year ?? 0) > 0) '${title.movie.year}',
  ?ratingOutOfTen(title.movie.rating),
  if (title.kind case final kind?) tonightKindText(kind),
].join('  ·  ');

String tonightKindText(TonightKind kind) => switch (kind) {
  TonightKind.film => 'trakt.movie',
  TonightKind.series => 'detail.format_tv',
}.tr();

/// Opens [title] the way the rest of the app would from where it was found.
DetailArgs tonightArgs(TonightCandidate title, {required bool play}) {
  final MovieEntity movie = title.movie;
  final provider = movie.provider.isEmpty ? null : movie.provider;
  return switch (title.reason) {
    StoppedReason(:final entry) when play => DetailArgs(
      contentUrl: movie.url,
      preview: movie,
      provider: provider,
      autoPlay: true,
      resumeEpisodeIndex: entry.nextEpisode == null
          ? entry.item.episodeIndex
          : null,
      startEpisode: entry.nextEpisode,
      startFromHistory: true,
    ),
    _ => DetailArgs(
      contentUrl: movie.url,
      preview: movie,
      provider: provider,
      autoPlay: play,
    ),
  };
}
