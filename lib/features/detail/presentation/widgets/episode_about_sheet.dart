import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import 'package:soplay/core/format/duration_text.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/presentation/widgets/fact_text.dart';

/// What an episode is about. Opened from its menu and never shown on the row,
/// where it would spoil the ones still to come.
Future<void> showEpisodeAbout(
  BuildContext context, {
  required EpisodeEntity episode,
  required String heading,
  Map<String, String> headers = const {},
}) => showAdaptiveModal<void>(
  context: context,
  backgroundColor: AppColors.background,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
  ),
  builder: (_) =>
      _EpisodeAbout(episode: episode, heading: heading, headers: headers),
);

class _EpisodeAbout extends StatelessWidget {
  const _EpisodeAbout({
    required this.episode,
    required this.heading,
    required this.headers,
  });

  final EpisodeEntity episode;
  final String heading;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context) {
    final image = episode.image ?? '';
    final facts = [
      if (episode.airdate?.isNotEmpty ?? false)
        airDateText(context, episode.airdate!),
      if (episode.runtime?.isNotEmpty ?? false) lengthText(episode.runtime!),
    ].join(' · ');

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.textSecondary.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (image.isNotEmpty) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: CachedNetworkImage(
                    imageUrl: image,
                    httpHeaders: headers.isEmpty ? null : headers,
                    fit: BoxFit.cover,
                    memCacheWidth: 1280,
                    placeholder: (_, _) =>
                        ColoredBox(color: AppColors.surfaceVariant),
                    errorWidget: (_, _, _) =>
                        ColoredBox(color: AppColors.surfaceVariant),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            Text(
              heading,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w700,
                height: 1.25,
              ),
            ),
            if (facts.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                facts,
                style: const TextStyle(
                  color: AppColors.textHint,
                  fontSize: 12.5,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              episode.overview!.trim(),
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14.5,
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
