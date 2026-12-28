// The merge is rebuilt from scratch on every flush — roughly four times a
// second for the length of a run — and it used to score every item by calling
// `SearchRelevance.score(title, query)`, which re-normalised the QUERY for each
// of them and allocated a fresh token Set on top. A sixty-leg run of twenty
// rows each, re-merged for ten seconds, was on the order of a thousand items
// times forty flushes times six regex passes over the same six characters, all
// on the UI isolate, which is what made the page stop answering the finger.
//
// The query is now derived once per run as a [ScoredQuery] and each hit carries
// the score it was given when its leg was merged. These tests pin the part of
// that which is observable: the same ordering either way, and a score on the
// hit rather than recomputed inside the comparator.
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/search/domain/entities/cross_search_result.dart';
import 'package:soplay/features/search/domain/services/search_relevance.dart';

MovieEntity _m(String title, String provider) => MovieEntity(
  externalId: '$provider:${title.hashCode}',
  title: title,
  description: '',
  slug: '',
  url: 'https://example.test/$provider/${title.hashCode}',
  provider: provider,
  thumbnail: null,
  year: null,
  rating: null,
  qualities: null,
  category: 'movie',
);

ProviderRef _ref(String id) =>
    ProviderRef(id: id, name: id, kind: ProviderKind.server);

ProviderSearchResult _leg(String id, List<String> titles) =>
    ProviderSearchResult(
      provider: _ref(id),
      items: [for (final t in titles) _m(t, id)],
      status: ProviderSearchStatus.ok,
    );

void main() {
  group('the precomputed query produces the same list', () {
    final legs = [
      _leg('a', [
        'Learn To Draw APK',
        'Naruto Shippuden',
        'Boruto: Naruto Next Generations',
      ]),
      _leg('b', ['Naruto', 'Narkoz', 'Naruto: Shippuuden']),
      _leg('c', ['Van Pis', 'Naruto']),
    ];

    test('passing the query and passing its ScoredQuery agree', () {
      final fromString = mergeSearchResults(legs, query: 'naruto');
      final fromScored = mergeSearchResults(
        legs,
        query: 'naruto',
        scored: ScoredQuery.of('naruto'),
      );

      expect(
        fromScored.map((g) => g.key).toList(),
        fromString.map((g) => g.key).toList(),
      );
    });

    test('and the best answer still leads', () {
      final merged = mergeSearchResults(legs, query: 'naruto');
      expect(merged.first.primary.title, 'Naruto');
    });

    test('no query scores nothing, so the source count decides', () {
      final merged = mergeSearchResults(legs);
      expect(
        merged.first.sourceCount,
        2,
        reason: 'with every score tied at zero the old tie-breakers stand',
      );
      expect(
        merged.every((g) => g.bestScore == 0),
        isTrue,
        reason: 'browsing has nothing to be relevant to, so nothing is scored',
      );
    });
  });

  group('a hit carries its own score', () {
    test('so the comparator never re-reads a title string', () {
      final merged = mergeSearchResults(
        [
          _leg('a', ['Naruto']),
        ],
        query: 'naruto',
      );
      expect(merged.single.hits.single.score, 1.0);
    });

    test('and a group is ranked by its best wording, not its first', () {
      // Sources title the same show differently. The merged card belongs where
      // whichever of those the query actually matched puts it — the leg that
      // happened to land first has no claim on it.
      final merged = mergeSearchResults(
        [
          _leg('a', ['Naruto Shippuuden Barcha qismlar']),
          _leg('b', ['Naruto Shippuden']),
        ],
        query: 'naruto shippuden',
      );
      final group = merged.firstWhere((g) => g.sourceCount == 1);
      expect(
        group.bestScore,
        greaterThan(0),
        reason: 'the hits merged or they did not, but either way the group '
            'takes the best score among them',
      );
      expect(
        merged.first.bestScore,
        merged.first.hits
            .map((h) => h.score)
            .reduce((a, b) => a > b ? a : b),
      );
    });
  });
}
