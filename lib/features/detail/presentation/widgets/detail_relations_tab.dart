import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'package:soplay/core/network/image_headers.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/core/widgets/side_scroll.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/detail/data/title_relations.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_empty_state.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_next_title.dart';
import 'package:soplay/features/detail/presentation/widgets/fact_text.dart';
import 'package:soplay/features/home/presentation/widgets/home_shared_widgets.dart';

/// What comes before and after this title.
///
/// ## Why this is not "Similar"
///
/// Similar answers "what else is like this", which a catalogue can guess at.
/// Relations answers "I finished Naruto, where is Shippuden" — a question with
/// exactly one right answer that nothing else in the app could produce. A
/// sequel is not similar to its prequel in any way a recommender measures; it
/// is the next thing, and until now finding it meant knowing its name.
///
/// ## Where the data comes from
///
/// AniList, which the app already talks to, resolved through the same link the
/// tracker uses. That link is the honest limit of this tab: a title nobody has
/// linked and whose name does not match anything on AniList has no relations to
/// show, and this says so rather than pretending the show has none.
///
/// ## What a tap does
///
/// Searches every source for that title. It deliberately does NOT try to open
/// it directly: AniList knows the title exists, not that any installed source
/// carries it, and a dead-end detail page is a worse answer than a search that
/// shows which sources have it.
class DetailRelationsTab extends StatefulWidget {
  const DetailRelationsTab({super.key, required this.query});

  final RelationsQuery query;

  @override
  State<DetailRelationsTab> createState() => _DetailRelationsTabState();
}

class _DetailRelationsTabState extends State<DetailRelationsTab> {
  TitleRelations get _service => getIt<TitleRelations>();

  List<AnilistRelation>? _relations;
  bool _loading = true;

  /// The lookup threw rather than answering.
  ///
  /// Without this the panel below could not tell a 429, an outage or a
  /// timeout from a title that genuinely has no sequels, and the pane is kept
  /// offstage by `DetailTabPanes`, so switching away and back does not retry
  /// either.
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final held = _service.held(widget.query);
    if (held != null) {
      _relations = held;
      _loading = false;
      return;
    }
    _load();
  }

  /// Asks again after a failure, from the Retry the empty panel offers.
  void _retry() {
    setState(() {
      _loading = true;
      _failed = false;
    });
    unawaited(_load());
  }

  Future<void> _load() async {
    List<AnilistRelation>? found;
    try {
      found = await _service.load(widget.query);
    } catch (e) {
      // Said quietly, in the tab itself: an error banner for a lookup nobody
      // asked for is noise.
      debugPrint('[relations] lookup failed: $e');
    }
    if (!mounted) return;
    setState(() {
      _relations = found ?? const [];
      _failed = found == null;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    // No AutomaticKeepAliveClientMixin here, deliberately. It works by sending
    // a KeepAliveNotification that only a lazy sliver list honours, and this
    // pane lives inside a SliverToBoxAdapter under an AnimatedSwitcher, which
    // disposes the outgoing child outright — nothing in that path handles the
    // notification, so the mixin would be inert while reading as a fix. What
    // actually stops the refetch is that the service keeps its answers.
    if (_loading) return const _RelationsPlaceholder();

    final relations = _relations ?? const <AnilistRelation>[];
    if (relations.isEmpty) {
      return DetailEmptyState(
        icon: _failed ? Icons.cloud_off_rounded : Icons.account_tree_outlined,
        message: _failed
            ? 'detail.relations_failed'.tr()
            : 'detail.no_relations'.tr(),
        actionLabel: _failed ? 'general.retry'.tr() : null,
        onAction: _failed ? _retry : null,
      );
    }

    // Grouped by relation type, in the order the entity ranks them: the sequel
    // is what somebody who just finished this is looking for, and burying it
    // under nine side stories would be sorting by nothing anyone cares about.
    final groups = <String, List<AnilistRelation>>{};
    for (final r in relations) {
      groups.putIfAbsent(r.relationType, () => []).add(r);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final entry in groups.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
              child: Text(
                _relationLabel(entry.key),
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
            ),
            SizedBox(
              height: _stripHeight(context),
              child: SideScroll(
                captionHeight: 48,
                builder: (scroll) => ListView.separated(
                  controller: scroll,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsetsDirectional.only(start: 16, end: 16),
                  itemCount: entry.value.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (_, i) => _RelationCard(
                    relation: entry.value[i],
                    onTap: () => openRelation(context, entry.value[i]),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// AniList's enum, in words.
  ///
  /// Unknown values fall through to the raw enum tidied up rather than being
  /// hidden: a relation type added upstream should still show the title it
  /// points at, even if the heading reads a little mechanical.
  static String _relationLabel(String type) {
    final key = 'detail.relation_${type.toLowerCase()}';
    final translated = key.tr();
    if (translated != key) return translated;
    return type.replaceAll('_', ' ');
  }
}

/// A cover, two lines of title and the format line, at the viewer's text size.
double _stripHeight(BuildContext context) {
  final text = MediaQuery.textScalerOf(context);
  return (156 + text.scale(12) * 1.25 * 2 + text.scale(10.5) * 1.4 + 2)
      .ceilToDouble();
}

/// This tab while AniList is being asked.
///
/// It used to be a bare 22px spinner — the only one of the five tabs that spun,
/// where the rest of the page shimmers, so waiting here looked like a different
/// kind of wait from waiting anywhere else. The blocks stand at the loaded
/// list's own measurements, heading included, so the relations drop into space
/// that was already held for them instead of shoving the tab downwards.
class _RelationsPlaceholder extends StatelessWidget {
  const _RelationsPlaceholder();

  @override
  Widget build(BuildContext context) {
    return ShimmerWrapper(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 18, 16, 10),
              child: HomeSkeletonBox(width: 96, height: 13, radius: 4),
            ),
            SizedBox(
              height: _stripHeight(context),
              child: const Padding(
                padding: EdgeInsetsDirectional.only(start: 16, end: 16),
                child: Row(
                  children: [
                    _RelationCardPlaceholder(),
                    SizedBox(width: 10),
                    _RelationCardPlaceholder(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RelationCardPlaceholder extends StatelessWidget {
  const _RelationCardPlaceholder();

  @override
  Widget build(BuildContext context) {
    // [_RelationCard]'s own numbers: 116 wide, a 116x150 cover at radius 10,
    // then the title and the format/year line.
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeSkeletonBox(width: 116, height: 150, radius: 10),
        SizedBox(height: 6),
        HomeSkeletonBox(width: 116, height: 12, radius: 4),
        SizedBox(height: 6),
        HomeSkeletonBox(width: 64, height: 10, radius: 4),
      ],
    );
  }
}

class _RelationCard extends StatelessWidget {
  const _RelationCard({required this.relation, required this.onTap});

  final AnilistRelation relation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cover = relation.coverImage;
    // Format and year in one line, skipping whichever is missing so the card
    // never shows a stray separator.
    final meta = [
      if (relation.format != null && relation.format!.isNotEmpty)
        titleFormatText(relation.format!),
      if (relation.year != null) '${relation.year}',
    ].join(' · ');

    return SizedBox(
      width: 116,
      child: InkWell(
        mouseCursor: clickCursor,
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 116,
                height: 150,
                child: cover == null || cover.isEmpty
                    ? ColoredBox(
                        color: AppColors.surfaceVariant,
                        child: const Icon(
                          Icons.movie_outlined,
                          color: AppColors.textHint,
                        ),
                      )
                    : CachedNetworkImage(
                        imageUrl: cover,
                        httpHeaders: posterImageHeaders(cover),
                        fit: BoxFit.cover,
                        memCacheWidth: 256,
                        placeholder: (_, _) =>
                            ColoredBox(color: AppColors.surfaceVariant),
                        errorWidget: (_, _, _) => ColoredBox(
                          color: AppColors.surfaceVariant,
                          child: const Icon(
                            Icons.movie_outlined,
                            color: AppColors.textHint,
                          ),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              relation.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 12,
                height: 1.25,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (meta.isNotEmpty)
              Text(
                meta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textHint,
                  fontSize: 10.5,
                  height: 1.4,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
