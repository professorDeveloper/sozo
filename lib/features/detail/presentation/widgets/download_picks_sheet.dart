import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'package:soplay/core/format/episode_place.dart';
import 'package:soplay/core/widgets/action_sheet.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/presentation/widgets/season_sheet.dart';
import 'package:soplay/features/download/domain/download_picks.dart';

/// "S1 · E5–9", or both ends in full when they are in different seasons.
String episodeRangeText(List<EpisodeEntity> episodes) {
  final first = episodes.first;
  final last = episodes.last;
  final from = episodePlaceText(first.numberLabel);
  if (first.episode == last.episode) return from;
  if (first.season == last.season) {
    return '$from–${last.numberInSeason ?? last.episode}';
  }
  return '$from – ${episodePlaceText(last.numberLabel)}';
}

/// Which episodes to download. An empty list means they are to be chosen from
/// the list, and null that nothing was.
Future<List<EpisodeEntity>?> showDownloadPicks(
  BuildContext context,
  DownloadPicks picks, {
  required String title,
}) {
  SheetAction<List<EpisodeEntity>> row(
    IconData icon,
    String label,
    List<EpisodeEntity> episodes,
  ) => SheetAction(
    value: episodes,
    icon: icon,
    label: label,
    hint: [
      episodeRangeText(episodes),
      if (episodes.length > 1)
        'tracker.n_episodes'.tr(args: ['${episodes.length}']),
    ].join(' · '),
  );
  return showActionSheet<List<EpisodeEntity>>(
    context,
    title: title,
    actions: [
      if (picks.next.isNotEmpty)
        row(
          Icons.playlist_play_rounded,
          'detail.download_next'.tr(),
          picks.next,
        ),
      if (picks.season.isNotEmpty)
        row(
          Icons.layers_rounded,
          seasonName(picks.seasonNumber!),
          picks.season,
        ),
      if (picks.unwatched.isNotEmpty)
        row(
          Icons.visibility_off_outlined,
          'detail.download_unwatched'.tr(),
          picks.unwatched,
        ),
      SheetAction(
        value: const [],
        icon: Icons.checklist_rounded,
        label: 'detail.download_choose'.tr(),
      ),
    ],
  );
}
