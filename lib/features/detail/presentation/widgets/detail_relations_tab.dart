import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/extensions/provider_media_kind.dart';
import 'package:soplay/core/matching/title_match.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/anilist/data/anilist_api.dart';
import 'package:soplay/features/anilist/data/anilist_link_store.dart';
import 'package:soplay/features/anilist/data/anilist_service.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/anilist/presentation/open_anilist_title.dart';
import 'package:soplay/features/detail/data/tmdb_relations.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_empty_state.dart';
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
  const DetailRelationsTab({
    super.key,
    required this.provider,
    required this.contentUrl,
    required this.title,
    this.year,
    this.isSerial,
    this.tmdbId,
    this.anilistId,
    this.isAnime,
  });

  final String provider;
  final String contentUrl;
  final String title;
  final int? year;
  final bool? isSerial;

  /// The catalogue's own ids, when the page came from one: no title search
  /// is needed to know what this is.
  final int? tmdbId;
  final int? anilistId;

  /// Whether [tmdbId] is Japanese animation. Null asks TMDB.
  final bool? isAnime;

  @override
  State<DetailRelationsTab> createState() => _DetailRelationsTabState();
}

class _DetailRelationsTabState extends State<DetailRelationsTab> {
  // From the container, not constructed here. `AnilistApi` carries its own
  // rate-limit and outage back-off in INSTANCE fields (`_throttledUntil`,
  // `_outageUntil`) plus its own Dio and connection pool. A fresh one per tab
  // state cannot see the app's 429 window and the app cannot see this tab's —
  // so during a throttle this tab fired the exact request the API's own
  // comment calls "a guaranteed failure", and its back-off reset every time
  // somebody switched tabs. Every other AniList call site in the app takes
  // these from getIt.
  AnilistApi get _api => getIt<AnilistService>().api;
  AnilistLinkStore get _links => getIt<AnilistLinkStore>();
  TmdbRelations get _tmdb => TmdbRelations(getIt<Dio>());

  List<AnilistRelation>? _relations;
  bool _loading = true;

  /// The lookup threw rather than answering.
  ///
  /// Without this the panel below could not tell a 429, an outage or a
  /// timeout from a title that genuinely has no sequels, and the pane is kept
  /// offstage by `DetailTabPanes`, so switching away and back does not retry
  /// either.
  bool _failed = false;

  /// The last title this tab resolved, and what it resolved to.
  ///
  /// The pane is a child of the detail page's `AnimatedSwitcher`, which drops
  /// the outgoing tab, so [initState] runs again every time somebody looks at
  /// Cast and comes back — and each run cost an AniList search plus a relations
  /// query for a list the app had shown a second earlier. One entry is all this
  /// needs: the detail page only ever has one title open.
  static String? _cachedKey;
  static List<AnilistRelation>? _cachedRelations;

  String get _key => '${widget.provider}\u0000${widget.contentUrl}';

  @override
  void initState() {
    super.initState();
    if (_cachedKey == _key) {
      _relations = _cachedRelations;
      _loading = false;
      return;
    }
    _load();
  }

  /// Only a list worth keeping: an empty one is cheap to ask for again.
  void _remember(List<AnilistRelation> relations) {
    if (relations.isEmpty) return;
    _cachedKey = _key;
    _cachedRelations = relations;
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
    try {
      // The existing link first, then a title match — the same order the
      // tracker resolves in, so a title linked by hand for tracking is already
      // linked here and needs no second lookup.
      var mediaId =
          _links.mediaIdFor(widget.provider, widget.contentUrl) ??
          widget.anilistId;
      TmdbTitle? tmdb;
      var tmdbFailed = false;
      if (mediaId == null && !widget.provider.opensReader) {
        // Films and series that are not anime: TMDB. AniList knows only
        // anime and manga, and its search answered "Grey's Anatomy" with
        // whatever anime shared a word with it.
        try {
          tmdb = await _tmdbTitle();
          if (tmdb != null && !tmdb.isAnime) {
            final related = await _tmdb.relationsOf(tmdb);
            if (related.isNotEmpty) return _show(related);
          }
        } catch (e) {
          debugPrint('[relations] tmdb lookup failed: $e');
          tmdbFailed = true;
        }
      }
      mediaId ??= await _anilistIdOf(widget.title);
      // A translated title finds nothing there; TMDB's own name may.
      final tmdbName = tmdb?.title ?? '';
      if (mediaId == null && tmdbName.isNotEmpty && tmdbName != widget.title) {
        mediaId = await _anilistIdOf(tmdbName);
      }
      var relations = mediaId == null
          ? const <AnilistRelation>[]
          : await _api.relations(mediaId);
      if (relations.isEmpty && tmdb != null && tmdb.isAnime) {
        relations = await _tmdb.relationsOf(tmdb);
      }
      _show(relations, failed: relations.isEmpty && tmdbFailed);
    } catch (e) {
      // Said quietly, in the tab itself: an error banner for a lookup nobody
      // asked for is noise.
      debugPrint('[relations] lookup failed: $e');
      _show(const [], failed: true);
    }
  }

  void _show(List<AnilistRelation> relations, {bool failed = false}) {
    _remember(relations);
    if (!mounted) return;
    setState(() {
      _relations = relations;
      _failed = failed;
      _loading = false;
    });
  }

  ContentMode get _mode => widget.provider.contentMode;

  Future<int?> _anilistIdOf(String title) async {
    final matches = await _api.searchMedia(
      title,
      perPage: 5,
      type: _mode == ContentMode.video ? 'ANIME' : 'MANGA',
    );
    return _confidentMatch(matches, title)?.id;
  }

  /// The TMDB title this page is, or null when nothing matches well enough.
  Future<TmdbTitle?> _tmdbTitle() async {
    final id = widget.tmdbId;
    if (id == null) {
      return _tmdb.find(
        widget.title,
        year: widget.year,
        isSerial: widget.isSerial,
      );
    }
    final isTv = widget.isSerial ?? false;
    final isAnime = widget.isAnime;
    return isAnime == null
        ? _tmdb.byId(id, isTv: isTv)
        : TmdbTitle(id: id, isTv: isTv, title: widget.title, isAnime: isAnime);
  }

  /// The search hit that is this title, not merely one sharing a word with
  /// it: the tab used to take AniList's first hit whatever it was.
  ///
  /// AniList files a novel and the manga drawn from it under one name and one
  /// type, so the format this source reads is tried first.
  AnilistMedia? _confidentMatch(List<AnilistMedia> matches, String query) {
    bool sameKind(AnilistMedia m) =>
        (m.format == 'NOVEL') == (_mode == ContentMode.novel);
    return _bestOf(matches.where(sameKind), query) ?? _bestOf(matches, query);
  }

  AnilistMedia? _bestOf(Iterable<AnilistMedia> matches, String query) {
    AnilistMedia? best;
    var bestScore = 0.0;
    for (final m in matches) {
      for (final name in [m.englishTitle, m.romajiTitle]) {
        if (name == null || name.isEmpty) continue;
        final match = TitleMatch.of(
          query: query,
          candidate: name,
          queryYear: widget.year,
          candidateYear: m.seasonYear,
        );
        if (match.isTrustworthy && match.score > bestScore) {
          best = m;
          bestScore = match.score;
        }
      }
    }
    return best;
  }

  void _open(AnilistRelation relation) {
    if (kStoreEdition) {
      openAnilistTitle(
        context,
        id: relation.id,
        title: relation.title,
        type: relation.type,
        format: relation.format,
        cover: relation.coverImage,
        year: relation.year,
      );
      return;
    }
    // Across every source, not the current one: a sequel is very often on a
    // different source than the season somebody just finished.
    context.push('/cross-search', extra: relation.title);
  }

  @override
  Widget build(BuildContext context) {
    // No AutomaticKeepAliveClientMixin here, deliberately. It works by sending
    // a KeepAliveNotification that only a lazy sliver list honours, and this
    // pane lives inside a SliverToBoxAdapter under an AnimatedSwitcher, which
    // disposes the outgoing child outright — nothing in that path handles the
    // notification, so the mixin would be inert while reading as a fix. What
    // actually stops the refetch is the static memo above.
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
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsetsDirectional.only(start: 16, end: 16),
                itemCount: entry.value.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (_, i) => _RelationCard(
                  relation: entry.value[i],
                  onTap: () => _open(entry.value[i]),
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
                        fit: BoxFit.cover,
                        memCacheWidth: 240,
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
