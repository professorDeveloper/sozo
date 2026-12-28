import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/action_sheet.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/domain/continue_watching.dart';
import 'package:soplay/features/home/presentation/widgets/home_movie_section.dart';
import 'package:soplay/features/home/presentation/widgets/home_shared_widgets.dart';
import 'package:soplay/features/recap/domain/recap.dart';
import 'package:soplay/features/recap/presentation/recap_sheet.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';

/// The thumbnail inside a Continue Watching card: 142dp wide — the 150dp card
/// less the 4dp padding down each side — at the height the rail has always
/// given it once its two caption lines are taken out.
const double _thumbnailHeight = 136.625;

class HistorySection extends StatelessWidget {
  const HistorySection({super.key, required this.items});

  final List<HistoryItem> items;

  @override
  Widget build(BuildContext context) {
    final entries = continueWatching(items);
    if (entries.isEmpty) return const SizedBox.shrink();
    final rest = entries.skip(1).take(20).toList();
    final showViewAll = entries.length >= 3;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Whole header strip is the target, like every other rail: the old
          // "View all" TextButton was a ~26dp tap target squeezed into the row.
          HomeSectionTapTarget(
            onTap: showViewAll ? () => context.push('/history') : null,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(17, 18, 20, 14),
              child: Row(
                children: [
                  const Icon(
                    Icons.history_rounded,
                    color: AppColors.textSecondary,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      (items.isNotEmpty &&
                                  items.first.provider.contentMode !=
                                      ContentMode.video
                              ? 'home.continue_reading'
                              : 'home.continue_watching')
                          .tr(),
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                    ),
                  ),
                  if (showViewAll) ...[
                    Text(
                      'home.view_all'.tr(),
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.textSecondary,
                      size: 18,
                    ),
                  ],
                ],
              ),
            ),
          ),
          _UpNextCard(entry: entries.first),
          if (rest.isNotEmpty) const SizedBox(height: 14),
          if (rest.isNotEmpty)
            SizedBox(
              // The thumbnail's height plus whatever the caption under it needs
              // at the reader's text size. A flat 170 here took the caption's
              // growth out of the thumbnail, which is the Column's [Expanded]
              // child, so at large text sizes the artwork was cropped instead of
              // the rail getting taller.
              height: homeRailHeight(context, posterHeight: _thumbnailHeight),
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: rest.length,
                itemBuilder: (_, i) => _HistoryCard(entry: rest[i]),
              ),
            ),
        ],
      ),
    );
  }
}

/// What a tap and a long press on a title do, shared by both cards.
mixin _ContinueActions {
  ContinueEntry get entry;

  HistoryItem get item => entry.item;

  /// What history already knows, so the detail page can draw the poster and
  /// the title at once instead of a grey skeleton.
  ///
  /// Every other row on Home passes a preview; Continue Watching did not, so
  /// the one card a returning viewer taps most opened emptiest. History holds
  /// the title, the artwork and the provider — the rest the page fetches
  /// anyway, and null here reads as "not known yet", not as "none".
  MovieEntity get _preview => MovieEntity(
    externalId: '',
    title: item.title,
    description: '',
    slug: '',
    url: item.contentUrl,
    provider: item.provider,
    thumbnail: item.thumbnail,
    year: null,
    rating: null,
    qualities: null,
    category: '',
  );

  void _openDetail(BuildContext context) {
    if (item.contentUrl.isEmpty) return;
    context.push(
      '/detail',
      extra: DetailArgs(
        contentUrl: item.contentUrl,
        preview: _preview,
        autoPlay: true,
        resumeEpisodeIndex: entry.nextEpisode == null
            ? item.episodeIndex
            : null,
        startEpisode: entry.nextEpisode,
        provider: item.provider,
      ),
    );
  }

  Future<void> _showActions(BuildContext context) async {
    final recap = RecapRequest.fromHistory(item);
    final action = await showActionSheet<_HistoryAction>(
      context,
      title: item.title,
      actions: [
        SheetAction(
          value: _HistoryAction.resume,
          icon: Icons.play_arrow_rounded,
          iconColor: AppColors.primary,
          label: entry.isUpNext ? 'detail.play'.tr() : 'player.resume'.tr(),
        ),
        if (recap != null)
          SheetAction(
            value: _HistoryAction.recap,
            icon: Icons.history_edu_rounded,
            label: 'recap.action'.tr(),
            hint: 'recap.action_hint'.tr(args: ['${recap.episode}']),
          ),
        SheetAction(
          value: _HistoryAction.remove,
          icon: Icons.delete_outline_rounded,
          iconColor: AppColors.error,
          label: 'home.remove_from_continue'.tr(),
        ),
      ],
    );
    if (!context.mounted) return;
    switch (action) {
      case _HistoryAction.resume:
        _openDetail(context);
      case _HistoryAction.recap:
        await RecapSheet.show(context, recap!);
      case _HistoryAction.remove:
        await getIt<HistoryService>().remove(item.storageKey);
      case null:
        break;
    }
  }

  /// "S2 E5", "EP 5", or nothing for a film.
  String? get _place {
    if (!item.isSerial || entry.episode == null) return null;
    return entry.place ?? 'home.ep_number'.tr(args: ['${entry.episode}']);
  }
}

/// The title watched last, large, with where it is and one button.
class _UpNextCard extends StatelessWidget with _ContinueActions {
  const _UpNextCard({required this.entry});

  @override
  final ContinueEntry entry;

  static String _left(Duration left) {
    final minutes = (left.inSeconds / 60).ceil();
    if (minutes < 60) return 'home.minutes_left'.tr(args: ['$minutes']);
    return 'detail.time_left'.tr(args: ['${minutes ~/ 60}h ${minutes % 60}m']);
  }

  @override
  Widget build(BuildContext context) {
    final reader = item.provider.contentMode != ContentMode.video;
    final left = reader ? null : entry.left;
    final where = [?_place, if (left != null) _left(left)].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: HoverTap(
        onTap: () => _openDetail(context),
        onLongPress: () => _showActions(context),
        onSecondaryTap: () => _showActions(context),
        borderRadius: 16,
        scale: 1.01,
        haptic: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  SizedBox(
                    width: 76,
                    height: 108,
                    child: HomeNetworkImage(
                      url: item.thumbnail,
                      borderRadius: BorderRadius.circular(10),
                      placeholderIcon: Icons.movie_outlined,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (entry.isUpNext) ...[
                          Text(
                            'home.next_episode'.tr(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.primary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                        ],
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                        if (where.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            where,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        if (entry.progress > 0) ...[
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: entry.progress,
                              minHeight: 4,
                              backgroundColor: Colors.white12,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                AppColors.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    width: 46,
                    height: 46,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      reader
                          ? Icons.menu_book_rounded
                          : Icons.play_arrow_rounded,
                      color: Colors.black,
                      size: reader ? 22 : 28,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget with _ContinueActions {
  const _HistoryCard({required this.entry});

  @override
  final ContinueEntry entry;

  @override
  Widget build(BuildContext context) {
    final label = item.episodeLabel?.trim();
    final episodeLabel = !item.isSerial
        ? null
        : entry.nextEpisode != null
        ? 'home.next_episode'.tr()
        : label != null && label.isNotEmpty
        ? label
        : null;
    final place = _place;
    return HoverTap(
      onTap: () => _openDetail(context),
      onLongPress: () => _showActions(context),
      onSecondaryTap: () => _showActions(context),
      child: SizedBox(
        width: 150,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      HomeNetworkImage(
                        url: item.thumbnail,
                        borderRadius: BorderRadius.zero,
                        placeholderIcon: Icons.movie_outlined,
                      ),
                      const Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: SizedBox(
                          height: 56,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                colors: [Color(0xDD000000), Color(0x00000000)],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (place != null)
                        Positioned(
                          top: 6,
                          left: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              place,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                height: 1,
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        right: 8,
                        bottom: 12,
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                      if (entry.progress > 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: LinearProgressIndicator(
                            value: entry.progress,
                            minHeight: 3,
                            backgroundColor: Colors.white24,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              AppColors.primary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              FixedTextLines(
                fontSize: 11.5,
                lineHeight: 1.25,
                child: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
              ),
              FixedTextLines(
                fontSize: 10,
                lineHeight: 1.3,
                child: episodeLabel == null
                    ? null
                    : Text(
                        episodeLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 10,
                          height: 1.3,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _HistoryAction { resume, recap, remove }
