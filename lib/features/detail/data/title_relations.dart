import 'package:flutter/foundation.dart';

import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/core/extensions/provider_media_kind.dart';
import 'package:soplay/core/matching/title_match.dart';
import 'package:soplay/features/anilist/data/anilist_api.dart';
import 'package:soplay/features/anilist/data/anilist_link_store.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/detail/data/tmdb_relations.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/features/detail/domain/services/record_memo.dart';

/// The title whose relations are asked for.
class RelationsQuery {
  const RelationsQuery({
    required this.provider,
    required this.contentUrl,
    required this.title,
    this.year,
    this.isSerial,
    this.tmdbId,
    this.anilistId,
    this.isAnime,
  });

  RelationsQuery.of(DetailEntity detail)
    : this(
        provider: detail.provider,
        contentUrl: detail.contentUrl,
        title: detail.title,
        year: detail.year,
        isSerial: detail.isSerial,
        tmdbId: detail.record?.tmdbId ?? detail.tmdbId,
        anilistId: detail.record?.anilistId,
        isAnime: detail.isAnime,
      );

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

  ContentMode get mode => provider.contentMode;
}

/// What comes before and after a title, from AniList or TMDB, whichever knows
/// it.
class TitleRelations {
  TitleRelations({
    required AnilistApi Function() anilist,
    required AnilistLinkStore Function() links,
    required TmdbRelations Function() tmdb,
  }) : _anilist = anilist,
       _links = links,
       _tmdb = tmdb;

  final AnilistApi Function() _anilist;
  final AnilistLinkStore Function() _links;
  final TmdbRelations Function() _tmdb;

  /// The card that offers a sequel and the Relations tab ask in turn, and the
  /// tab is built again every time it is looked at.
  final RecordMemo<List<AnilistRelation>> _memo = RecordMemo(size: 6);

  static String _key(RelationsQuery q) => '${q.provider}\u0000${q.contentUrl}';

  List<AnilistRelation>? held(RelationsQuery query) => _memo.get(_key(query));

  /// Throws when neither catalogue answered: that is not a title without a
  /// sequel.
  Future<List<AnilistRelation>> load(RelationsQuery query) async {
    final kept = held(query);
    if (kept != null) return kept;
    final found = await _load(query);
    if (found.isNotEmpty) _memo.put(_key(query), found);
    return found;
  }

  Future<List<AnilistRelation>> _load(RelationsQuery query) async {
    // The existing link first, then a title match — the same order the
    // tracker resolves in, so a title linked by hand for tracking is already
    // linked here and needs no second lookup.
    var mediaId =
        _links().mediaIdFor(query.provider, query.contentUrl) ??
        query.anilistId;
    TmdbTitle? tmdb;
    Object? tmdbError;
    if (mediaId == null && !query.provider.opensReader) {
      // Films and series that are not anime: TMDB. AniList knows only
      // anime and manga, and its search answered "Grey's Anatomy" with
      // whatever anime shared a word with it.
      try {
        tmdb = await _tmdbTitle(query);
        if (tmdb != null && !tmdb.isAnime) {
          final related = await _tmdb().relationsOf(tmdb);
          if (related.isNotEmpty) return related;
        }
      } catch (e) {
        debugPrint('[relations] tmdb lookup failed: $e');
        tmdbError = e;
      }
    }
    mediaId ??= await _anilistIdOf(query, query.title);
    // A translated title finds nothing there; TMDB's own name may.
    final tmdbName = tmdb?.title ?? '';
    if (mediaId == null && tmdbName.isNotEmpty && tmdbName != query.title) {
      mediaId = await _anilistIdOf(query, tmdbName);
    }
    var relations = mediaId == null
        ? const <AnilistRelation>[]
        : await _anilist().relations(mediaId);
    if (relations.isEmpty && tmdb != null && tmdb.isAnime) {
      relations = await _tmdb().relationsOf(tmdb);
    }
    if (relations.isEmpty && tmdbError != null) throw tmdbError;
    return relations;
  }

  Future<int?> _anilistIdOf(RelationsQuery query, String title) async {
    final matches = await _anilist().searchMedia(
      title,
      perPage: 5,
      type: query.mode == ContentMode.video ? 'ANIME' : 'MANGA',
    );
    return _confidentMatch(query, matches, title)?.id;
  }

  /// The TMDB title this page is, or null when nothing matches well enough.
  Future<TmdbTitle?> _tmdbTitle(RelationsQuery query) async {
    final id = query.tmdbId;
    if (id == null) {
      return _tmdb().find(
        query.title,
        year: query.year,
        isSerial: query.isSerial,
      );
    }
    final isTv = query.isSerial ?? false;
    final isAnime = query.isAnime;
    return isAnime == null
        ? _tmdb().byId(id, isTv: isTv)
        : TmdbTitle(id: id, isTv: isTv, title: query.title, isAnime: isAnime);
  }

  /// The search hit that is this title, not merely one sharing a word with
  /// it.
  ///
  /// AniList files a novel and the manga drawn from it under one name and one
  /// type, so the format this source reads is tried first.
  static AnilistMedia? _confidentMatch(
    RelationsQuery query,
    List<AnilistMedia> matches,
    String title,
  ) {
    bool sameKind(AnilistMedia m) =>
        (m.format == 'NOVEL') == (query.mode == ContentMode.novel);
    return _bestOf(query, matches.where(sameKind), title) ??
        _bestOf(query, matches, title);
  }

  static AnilistMedia? _bestOf(
    RelationsQuery query,
    Iterable<AnilistMedia> matches,
    String title,
  ) {
    AnilistMedia? best;
    var bestScore = 0.0;
    for (final m in matches) {
      for (final name in [m.englishTitle, m.romajiTitle]) {
        if (name == null || name.isEmpty) continue;
        final match = TitleMatch.of(
          query: title,
          candidate: name,
          queryYear: query.year,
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
}

/// The one to go on to after finishing a title: its sequel, in the form this
/// page is watched or read in, and out already.
AnilistRelation? sequelIn(List<AnilistRelation> relations, ContentMode mode) {
  bool fits(AnilistRelation r) {
    if (r.isNextFilm) return mode == ContentMode.video;
    if (r.relationType.toUpperCase() != 'SEQUEL' || !r.isOut) return false;
    return switch (mode) {
      ContentMode.video => r.type != 'MANGA',
      ContentMode.manga => r.type == 'MANGA' && r.format != 'NOVEL',
      ContentMode.novel => r.type == 'MANGA' && r.format == 'NOVEL',
    };
  }

  return relations.where(fits).firstOrNull;
}
