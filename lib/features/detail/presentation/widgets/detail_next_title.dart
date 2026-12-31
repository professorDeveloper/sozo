import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:soplay/core/network/image_headers.dart';
import 'package:soplay/core/content/catalogue.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/tv/tv.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/anilist/presentation/open_anilist_title.dart';
import 'package:soplay/features/detail/data/title_relations.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/detail/presentation/widgets/fact_text.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';

/// Looks for [relation] on every source: a sequel is very often on another one
/// than the season somebody just finished.
void openRelation(BuildContext context, AnilistRelation relation) {
  if (kStoreEdition) return openRelationRecord(context, relation);
  unawaited(context.push('/cross-search', extra: relation.title));
}

/// The relation's own page in the catalogue it was read from. Only AniList
/// gives a relation a type.
@visibleForTesting
void openRelationRecord(BuildContext context, AnilistRelation relation) {
  if (relation.type != null) {
    return openAnilistTitle(
      context,
      id: relation.id,
      title: relation.title,
      type: relation.type,
      format: relation.format,
      cover: relation.coverImage,
      year: relation.year,
    );
  }
  final kind = relation.format == 'TV' ? 'tv' : 'movie';
  final url = 'https://www.themoviedb.org/$kind/${relation.id}';
  unawaited(
    context.push(
      '/detail',
      extra: DetailArgs(
        contentUrl: url,
        provider: Catalogue.tmdb.id,
        preview: MovieEntity.brief(
          title: relation.title,
          url: url,
          provider: Catalogue.tmdb.id,
          thumbnail: relation.coverImage,
          year: relation.year,
        ),
      ),
    ),
  );
}

/// The sequel of a title that has been finished. Nothing until it is known,
/// and nothing when there is none.
class DetailNextTitle extends StatefulWidget {
  const DetailNextTitle({super.key, required this.query});

  final RelationsQuery query;

  @override
  State<DetailNextTitle> createState() => _DetailNextTitleState();
}

class _DetailNextTitleState extends State<DetailNextTitle> {
  final TitleRelations _service = getIt<TitleRelations>();
  AnilistRelation? _next;

  @override
  void initState() {
    super.initState();
    _find();
  }

  @override
  void didUpdateWidget(DetailNextTitle old) {
    super.didUpdateWidget(old);
    if (old.query.contentUrl == widget.query.contentUrl) return;
    _next = null;
    _find();
  }

  void _find() {
    final query = widget.query;
    final held = _service.held(query);
    if (held != null) {
      _next = sequelIn(held, query.mode);
      return;
    }
    unawaited(_load(query));
  }

  Future<void> _load(RelationsQuery query) async {
    try {
      final found = sequelIn(await _service.load(query), query.mode);
      if (!mounted || found == null) return;
      if (query.contentUrl != widget.query.contentUrl) return;
      setState(() => _next = found);
    } catch (e) {
      debugPrint('[next title] $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final next = _next;
    if (next == null) return const SizedBox(width: double.infinity);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: _Card(next: next, onTap: () => openRelation(context, next)),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.next, required this.onTap});

  final AnilistRelation next;
  final VoidCallback onTap;

  static const double _width = 52;
  static const double _height = 76;

  @override
  Widget build(BuildContext context) {
    final cover = next.coverImage ?? '';
    final facts = [
      if (next.format?.isNotEmpty ?? false) titleFormatText(next.format!),
      if (next.year != null) '${next.year}',
    ].join(' · ');
    final body = Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: SizedBox(
              width: _width,
              height: _height,
              child: cover.isEmpty
                  ? const _NoCover()
                  : CachedNetworkImage(
                      imageUrl: cover,
                      httpHeaders: posterImageHeaders(cover),
                      fit: BoxFit.cover,
                      memCacheWidth: 192,
                      placeholder: (_, _) => const _NoCover(),
                      errorWidget: (_, _, _) => const _NoCover(),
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
                  'detail.next_in_series'.tr(),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  next.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (facts.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    facts,
                    style: const TextStyle(
                      color: AppColors.textHint,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.chevron_right_rounded, color: AppColors.textHint),
        ],
      ),
    );
    final shape = BorderRadius.circular(16);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Material(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: isTvPlatform
            ? TvFocusable(
                onPressed: onTap,
                borderRadius: 16,
                scale: 1.0,
                child: body,
              )
            : InkWell(
                mouseCursor: clickCursor,
                onTap: onTap,
                focusColor: Colors.white.withValues(alpha: 0.14),
                child: Semantics(button: true, child: body),
              ),
      ),
    );
  }
}

class _NoCover extends StatelessWidget {
  const _NoCover();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.surfaceVariant,
    child: const Icon(
      Icons.movie_outlined,
      color: AppColors.textHint,
      size: 20,
    ),
  );
}
