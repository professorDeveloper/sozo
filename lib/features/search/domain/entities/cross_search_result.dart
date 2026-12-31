import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/profile/domain/entities/provider_entity.dart';
import 'package:soplay/features/search/domain/services/search_relevance.dart';

/// How a provider is searched. Decides the dispatch path in [CrossSearchEngine].
enum ProviderKind {
  /// On-device extension host: Kotlin (`cs:` / `an:` / `mn:`) or the
  /// JavaScript runtime (`my:`). Both run entirely on the device and may need
  /// to fetch the extension itself before the first call, which is why they
  /// share the engine's longer per-provider budget.
  channel,

  /// On-device full-scope JS extractor.
  js,

  /// Backend (`/contents/search`) — provider-agnostic; collapses to one call.
  server,
}

/// Outcome of one provider's search leg.
enum ProviderSearchStatus { ok, empty, timeout, error }

/// A lightweight, UI-facing handle to a provider participating in cross-search.
class ProviderRef {
  const ProviderRef({
    required this.id,
    required this.name,
    required this.kind,
    this.image,
    String? healthKey,
  }) : healthKey = healthKey ?? id;

  final String id;

  /// See [ProviderEntity.healthKey].
  final String healthKey;
  final String name;
  final String? image;
  final ProviderKind kind;

  static ProviderKind kindOf(String id, {required bool scopesAll}) {
    if (id.startsWith('cs:') ||
        id.startsWith('an:') ||
        id.startsWith('mn:') ||
        id.startsWith('my:') ||
        id.startsWith('jf:') ||
        id.startsWith('st:') ||
        id.startsWith('ia:')) {
      return ProviderKind.channel;
    }
    return scopesAll ? ProviderKind.js : ProviderKind.server;
  }

  factory ProviderRef.fromEntity(ProviderEntity p) => ProviderRef(
    id: p.id,
    name: p.name,
    image: p.image.isEmpty ? null : p.image,
    kind: kindOf(p.id, scopesAll: p.scopesAll),
    healthKey: p.healthKey,
  );
}

/// One provider's search result (may be empty / timed-out / errored).
class ProviderSearchResult {
  const ProviderSearchResult({
    required this.provider,
    required this.items,
    required this.status,
    this.page = 1,
    this.totalPages = 1,
    this.message = '',
  });

  final ProviderRef provider;
  final List<MovieEntity> items;
  final ProviderSearchStatus status;
  final int page;
  final int totalPages;

  /// Why this leg failed, when it did. Shown next to the source's name instead
  /// of being reduced to a count of anonymous failures.
  final String message;

  bool get hasItems => items.isNotEmpty;
  bool get hasMore => page < totalPages;

  ProviderSearchResult copyWith({
    List<MovieEntity>? items,
    ProviderSearchStatus? status,
    int? page,
    int? totalPages,
    String? message,
  }) => ProviderSearchResult(
    provider: provider,
    items: items ?? this.items,
    status: status ?? this.status,
    page: page ?? this.page,
    totalPages: totalPages ?? this.totalPages,
    message: message ?? this.message,
  );
}

/// One source's copy of a title.
class TitleHit {
  const TitleHit({required this.provider, required this.item, this.score = 0});

  final ProviderRef provider;
  final MovieEntity item;

  /// How well this source's wording of the title answers the query, computed
  /// once when the leg is merged.
  ///
  /// Carried on the hit rather than recomputed in the sort: the comparator runs
  /// O(n log n) times over the same groups, and every one of those comparisons
  /// used to re-normalise a title string. Zero where nothing scored it — a rail
  /// built straight from a leg, which has no ordering to compute.
  final double score;
}

/// The same title as carried by one or more sources.
///
/// This is the whole point of cross-search: without it the user has to scroll
/// N per-source rails to discover that one title is on N sources.
class MergedSearchTitle {
  MergedSearchTitle({required this.key, required this.hits, this.year});

  final String key;
  final List<TitleHit> hits;
  final int? year;

  MovieEntity get primary => hits.first.item;
  ProviderRef get primaryProvider => hits.first.provider;
  int get sourceCount => hits.map((h) => h.provider.id).toSet().length;

  /// The best any contributing source's wording scored.
  ///
  /// Best, not first: sources title the same show differently — "Naruto
  /// Shippuden" on one, "Naruto: Shippuuden" on another — and the merged card
  /// belongs where whichever of those the query actually matched puts it.
  double get bestScore =>
      hits.fold<double>(0, (best, h) => h.score > best ? h.score : best);
}

/// Title key used to merge hits across sources: lowercased, punctuation and a
/// trailing "(year)" removed, leading article dropped, whitespace collapsed.
String normalizedTitleKey(String title) {
  var t = title.toLowerCase().trim();
  t = t.replaceAll(RegExp(r'[\(\[]\s*(19|20)\d{2}\s*[\)\]]'), ' ');
  // Unicode-aware, not an alphabet whitelist. The whitelist kept Latin,
  // Cyrillic and Arabic, so a Japanese, Korean, Chinese, Thai, Greek or Hebrew
  // title produced an EMPTY key — and the merge below skips an empty key
  // outright, which dropped those rows from an all-source result while the
  // count still included them. The page then reported N results and rendered
  // none of them.
  t = t.replaceAll(RegExp(r'[^\p{L}\p{N} ]+', unicode: true), ' ');
  t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
  for (final article in const ['the ', 'a ', 'an ']) {
    if (t.startsWith(article)) {
      t = t.substring(article.length);
      break;
    }
  }
  return t;
}

/// Groups every leg's items into one list of titles.
///
/// Two hits merge when their [normalizedTitleKey] matches and their years are
/// compatible — equal, or missing on at least one side, because extension hosts
/// almost never populate a year.
///
/// [query] decides the order. Without it the list was sorted by how many
/// sources carried a title, which sounds like popularity and is not: two
/// sources that both pad their results with the same unrelated film outranked
/// the one source holding an exact match. Relevance leads, and the source count
/// breaks ties among titles that answer the query equally well — which is where
/// it was always a good signal.
///
/// [scored] is the same query, normalised and tokenised once. The merge is
/// rebuilt from scratch on every flush — roughly four times a second for the
/// length of a run — and scoring each item used to re-derive the query's
/// normalisation and token set per item, so a sixty-leg run spent thousands of
/// regex passes on the UI isolate deriving the same six characters. Pass the
/// run's own [ScoredQuery] where there is one; [query] alone still works and
/// builds one here.
List<MergedSearchTitle> mergeSearchResults(
  List<ProviderSearchResult> legs, {
  String query = '',
  ScoredQuery? scored,
}) {
  final groups = <String, List<MergedSearchTitle>>{};
  final ordered = <MergedSearchTitle>[];
  final q = scored ?? ScoredQuery.of(query);
  final rank = !q.isEmpty;

  for (final leg in legs) {
    for (final item in leg.items) {
      // A title that still normalises to nothing — punctuation and emoji only —
      // falls back to its raw text rather than being dropped. Merging on the
      // raw string is a weaker key, but a row the viewer cannot see is worse
      // than one that failed to merge with its twin.
      final normalised = normalizedTitleKey(item.title);
      final key = normalised.isEmpty
          ? item.title.toLowerCase().trim()
          : normalised;
      if (key.isEmpty) continue;
      // Scored here, where the item is first seen, so the comparator below
      // compares numbers instead of re-normalising title strings.
      final hit = TitleHit(
        provider: leg.provider,
        item: item,
        score: rank ? SearchRelevance.scoreWith(item.title, q) : 0,
      );
      final bucket = groups.putIfAbsent(key, () => <MergedSearchTitle>[]);
      final match = bucket
          .where(
            (g) => g.year == null || item.year == null || g.year == item.year,
          )
          .firstOrNull;
      if (match == null) {
        final group = MergedSearchTitle(key: key, year: item.year, hits: [hit]);
        bucket.add(group);
        ordered.add(group);
      } else {
        match.hits.add(hit);
      }
    }
  }

  // Ties keep arrival order: a rail that reorders under the user's finger is
  // how a tap lands on a different title than the one that was under it.
  final indexed =
      [
        for (var i = 0; i < ordered.length; i++)
          (index: i, group: ordered[i], score: ordered[i].bestScore),
      ]..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) return byScore;
        final byCount = b.group.sourceCount.compareTo(a.group.sourceCount);
        return byCount != 0 ? byCount : a.index.compareTo(b.index);
      });
  return [for (final e in indexed) e.group];
}
