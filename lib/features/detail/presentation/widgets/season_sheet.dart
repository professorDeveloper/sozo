import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'package:soplay/core/network/image_headers.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/features/detail/domain/run_seasons.dart';

String seasonName(int number) => number == 0
    ? 'episodes.specials'.tr()
    : 'episodes.season_n'.tr(args: ['$number']);

/// Which season to show, with its poster and how much of it is watched.
Future<int?> showSeasonSheet(
  BuildContext context, {
  required List<RunSeason> seasons,
  required int? selected,
  String? poster,
}) => showAdaptiveModal<int>(
  context: context,
  isScrollControlled: true,
  backgroundColor: AppColors.background,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
  ),
  builder: (context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.7,
    ),
    child: SafeArea(
      top: false,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Text(
              'movie.seasons'.tr(),
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          for (final season in seasons)
            _SeasonRow(
              season: season,
              selected: season.number == selected,
              poster: season.info?.poster ?? poster,
              onTap: () => Navigator.of(context).pop(season.number),
            ),
        ],
      ),
    ),
  ),
);

class _SeasonRow extends StatelessWidget {
  const _SeasonRow({
    required this.season,
    required this.selected,
    required this.poster,
    required this.onTap,
  });

  final RunSeason season;
  final bool selected;
  final String? poster;
  final VoidCallback onTap;

  static const double _width = 46;
  static const double _height = 68;

  @override
  Widget build(BuildContext context) {
    final poster = this.poster;
    final begun = season.watched > 0;
    final facts = [
      begun
          ? 'detail.episodes_count_of'.plural(
              season.count,
              args: ['${season.watched}', '${season.count}'],
            )
          : 'tracker.n_episodes'.plural(season.count),
      if (season.info?.year case final int year) '$year',
    ].join(' · ');

    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: clickCursor,
          onTap: onTap,
          autofocus: isTvPlatform && selected,
          focusColor: Colors.white.withValues(alpha: 0.16),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: _width,
                    height: _height,
                    child: poster == null || poster.isEmpty
                        ? const _NoPoster()
                        : CachedNetworkImage(
                            imageUrl: poster,
                            httpHeaders: posterImageHeaders(poster),
                            fit: BoxFit.cover,
                            memCacheWidth:
                                (_width *
                                        MediaQuery.devicePixelRatioOf(context))
                                    .round(),
                            placeholder: (_, _) => const _NoPoster(),
                            errorWidget: (_, _, _) => const _NoPoster(),
                          ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        seasonName(season.number),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        facts,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (begun) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: season.progress,
                            minHeight: 3,
                            backgroundColor: AppColors.surfaceVariant,
                            valueColor: AlwaysStoppedAnimation(
                              AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (selected)
                  Icon(Icons.check_rounded, color: AppColors.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NoPoster extends StatelessWidget {
  const _NoPoster();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.surfaceVariant,
    child: const Icon(
      Icons.layers_rounded,
      color: AppColors.textHint,
      size: 18,
    ),
  );
}
