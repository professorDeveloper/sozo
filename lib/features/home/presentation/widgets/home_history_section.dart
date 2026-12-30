import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/format/duration_text.dart';
import 'package:soplay/core/format/episode_place.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/action_sheet.dart';
import 'package:soplay/core/widgets/tinted_card.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/history/data/chapter_read.dart';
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
    final entries = continueWatching(items, read: chapterRead);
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
                      (entries.first.item.provider.contentMode !=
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

  bool get reader => item.provider.contentMode != ContentMode.video;

  String get _next =>
      (reader ? 'manga.next_chapter' : 'home.next_episode').tr();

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
        startFromHistory: true,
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
          icon: reader ? Icons.menu_book_rounded : Icons.play_arrow_rounded,
          iconColor: AppColors.primary,
          label: !entry.isUpNext
              ? 'player.resume'.tr()
              : reader
              ? 'detail.read'.tr()
              : 'detail.play'.tr(),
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

  /// "S2 · E5", "EP 5", "Chapter 5", or nothing for a film. Which chapter comes
  /// next only the list can tell.
  String? get _place {
    if (!item.isSerial || entry.episode == null) return null;
    if (reader) {
      if (entry.nextEpisode != null) return null;
      final name = item.episodeLabel?.trim() ?? '';
      final number = name.isEmpty
          ? '${entry.episode}'
          : plainChapterNumber(name);
      return number == null ? name : 'social.chapter_one'.tr(args: [number]);
    }
    final place = entry.place;
    return place != null
        ? episodePlaceText(place)
        : 'home.ep_number'.tr(args: ['${entry.episode}']);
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
    return 'detail.time_left'.tr(args: [durationText(left)]);
  }

  @override
  Widget build(BuildContext context) {
    final left = reader ? null : entry.left;
    final where = [?_place, if (left != null) _left(left)].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Stack(
          children: [
            Semantics(
              container: true,
              button: true,
              onTap: () => _openDetail(context),
              onLongPress: () => _showActions(context),
              label: [
                entry.isUpNext ? _next : 'player.resume'.tr(),
                item.title,
                if (where.isNotEmpty) where,
              ].join('. '),
              child: ExcludeSemantics(
                child: HoverTap(
                  onTap: () => _openDetail(context),
                  onLongPress: () => _showActions(context),
                  onSecondaryTap: () => _showActions(context),
                  borderRadius: 20,
                  scale: 1.01,
                  haptic: true,
                  child: TintedCard(
                    imageUrl: item.thumbnail,
                    child: _body(where),
                  ),
                ),
              ),
            ),
            // Holding the card opens the same sheet, and nothing said so.
            PositionedDirectional(
              top: 0,
              end: 0,
              child: IconButton(
                onPressed: () => _showActions(context),
                tooltip: 'downloads.title_actions'.tr(),
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 44,
                ),
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.more_horiz_rounded, size: 20),
                color: Colors.white.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(String where) => Padding(
    padding: const EdgeInsets.all(12),
    child: Row(
      children: [
        SizedBox(
          width: 76,
          height: 108,
          child: HomeNetworkImage(
            url: item.thumbnail,
            borderRadius: BorderRadius.circular(12),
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
                  _next,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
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
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              if (where.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  where,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              if (entry.progress > 0) ...[
                const SizedBox(height: 12),
                _ProgressLine(value: entry.progress),
              ],
            ],
          ),
        ),
        const SizedBox(width: 14),
        // Low in the card, clear of the button over it.
        SizedBox(
          height: 108,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: 48,
              height: 48,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: Icon(
                reader ? Icons.menu_book_rounded : Icons.play_arrow_rounded,
                color: Colors.black,
                size: reader ? 22 : 28,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(2),
    child: LinearProgressIndicator(
      value: value.clamp(0.02, 1),
      minHeight: 4,
      backgroundColor: Colors.white.withValues(alpha: 0.2),
      valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
    ),
  );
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
        ? _next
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
                  borderRadius: BorderRadius.circular(14),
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
                      // A chapter's name is the line under the title already.
                      if (place != null && place != episodeLabel)
                        PositionedDirectional(
                          top: 8,
                          start: 8,
                          end: 8,
                          child: Align(
                            alignment: AlignmentDirectional.topStart,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: ShapeDecoration(
                                color: Colors.black.withValues(alpha: 0.6),
                                shape: const StadiumBorder(),
                              ),
                              child: Text(
                                place,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  height: 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (entry.progress > 0)
                        Positioned(
                          left: 10,
                          right: 10,
                          bottom: 9,
                          child: _ProgressLine(value: entry.progress),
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
