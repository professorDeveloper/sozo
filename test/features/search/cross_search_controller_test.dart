import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/analytics/analytics.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/search/domain/entities/cross_search_result.dart';
import 'package:soplay/features/search/domain/services/cross_search_engine.dart';
import 'package:soplay/features/search/presentation/blocs/cross_search_controller.dart';

/// A fan-out that emits results without touching a network, a WebView or a
/// plugin host — the controller's batching is the thing under test, and the
/// real engine's dependencies would only be faked into silence anyway.
class _StubFanOut implements SearchFanOut {
  _StubFanOut(this.emit);

  /// Drives what the run produces, so a test can decide when legs land.
  final void Function(StreamController<ProviderSearchResult> out) emit;

  @override
  Stream<ProviderSearchResult> search({
    required List<ProviderRef> set,
    required String query,
    int page = 1,
    int concurrency = 5,
    Duration perProviderTimeout = const Duration(seconds: 10),
  }) {
    final out = StreamController<ProviderSearchResult>();
    emit(out);
    return out.stream;
  }

  /// The stub searches exactly what it is given: the ceiling is the engine's
  /// job and has its own test.
  @override
  List<ProviderRef> planLegs(List<ProviderRef> set, {int limit = 60}) => set;

  @override
  Future<ProviderSearchResult> searchProvider(
    ProviderRef ref,
    String query, {
    int page = 1,
    Duration timeout = const Duration(seconds: 10),
    bool deliberate = false,
  }) async =>
      throw UnimplementedError();
}

/// Captures what a run reported, without a network client behind it.
class _Analytics extends Analytics {
  _Analytics() : super(suppressed: () => true);

  final events = <(AnalyticsEvent, Map<String, Object?>)>[];

  @override
  void track(AnalyticsEvent event, {Map<String, Object?> props = const {}}) =>
      events.add((event, props));
}

ProviderRef _ref(int i) =>
    ProviderRef(id: 'p$i', name: 'Provider $i', kind: ProviderKind.server);

MovieEntity _item(int i) => MovieEntity(
      externalId: 'x$i',
      title: 'Naruto $i',
      description: '',
      slug: 's$i',
      url: 'https://example.test/$i',
      provider: 'p$i',
      thumbnail: null,
      year: null,
      rating: null,
      qualities: null,
      category: "",
    );

ProviderSearchResult _leg(int i, {int page = 1, int totalPages = 1}) =>
    ProviderSearchResult(
      provider: _ref(i),
      items: [_item(i)],
      status: ProviderSearchStatus.ok,
      page: page,
      totalPages: totalPages,
    );

/// A fan-out whose per-provider search is held open until the test releases it.
///
/// `loadMore` and `retryProvider` are plain awaited futures with no
/// subscription to cancel, so the only thing that can stop them writing an old
/// run's rows into a new one is the run token. This stub is how a test gets to
/// stand between the call and its answer.
class _PagingFanOut implements SearchFanOut {
  _PagingFanOut(this.emit);

  final void Function(StreamController<ProviderSearchResult> out) emit;

  /// Every query `searchProvider` was asked for, in order.
  final queries = <String>[];
  final pending = <Completer<ProviderSearchResult>>[];

  @override
  Stream<ProviderSearchResult> search({
    required List<ProviderRef> set,
    required String query,
    int page = 1,
    int concurrency = 5,
    Duration perProviderTimeout = const Duration(seconds: 10),
  }) {
    final out = StreamController<ProviderSearchResult>();
    emit(out);
    return out.stream;
  }

  @override
  List<ProviderRef> planLegs(List<ProviderRef> set, {int limit = 60}) => set;

  @override
  Future<ProviderSearchResult> searchProvider(
    ProviderRef ref,
    String query, {
    int page = 1,
    Duration timeout = const Duration(seconds: 10),
    bool deliberate = false,
  }) {
    queries.add(query);
    final completer = Completer<ProviderSearchResult>();
    pending.add(completer);
    return completer.future;
  }
}

void main() {
  test('a thousand legs do not cause a thousand rebuilds', () {
    // The bug this guards: every arriving leg used to trigger a full
    // `mergeSearchResults` — which regroups and re-scores every item collected
    // so far — plus a `notifyListeners`. That is quadratic in the number of
    // sources, on the UI isolate, and it is what made an all-source search
    // stop responding on a device with a large provider list.
    fakeAsync((async) {
      const legs = 1000;
      late StreamController<ProviderSearchResult> out;
      final controller = CrossSearchController(
        engine: _StubFanOut((c) => out = c),
        set: [for (var i = 0; i < legs; i++) _ref(i)],
      );

      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.onQueryChanged('naruto');
      async.elapse(const Duration(milliseconds: 500)); // past the debounce
      final beforeLegs = notifications;

      // Every leg lands inside one flush window.
      for (var i = 0; i < legs; i++) {
        out.add(_leg(i));
      }
      async.elapse(const Duration(milliseconds: 300));

      final forLegs = notifications - beforeLegs;
      expect(
        forLegs,
        lessThan(5),
        reason: '$legs legs in one window should coalesce into a handful of '
            'rebuilds, not one each',
      );
      expect(controller.merged, hasLength(legs));

      controller.dispose();
    });
  });

  test('the last legs are not stranded in an unflushed window', () {
    // The batching's own failure mode: a run that ends while results are still
    // sitting in the current window would report itself finished on a list that
    // does not contain them.
    fakeAsync((async) {
      late StreamController<ProviderSearchResult> out;
      final controller = CrossSearchController(
        engine: _StubFanOut((c) => out = c),
        set: [_ref(0), _ref(1)],
      );

      controller.onQueryChanged('naruto');
      async.elapse(const Duration(milliseconds: 500));

      out.add(_leg(0));
      out.add(_leg(1));
      // Closing immediately, well inside the 250ms window.
      out.close();
      async.elapse(const Duration(milliseconds: 10));

      expect(controller.phase, CrossSearchPhase.done);
      expect(controller.merged, hasLength(2),
          reason: 'both legs must be merged before the run reports done');

      controller.dispose();
    });
  });

  test('a new query drops the previous run\'s pending flush', () {
    fakeAsync((async) {
      final controllers = <StreamController<ProviderSearchResult>>[];
      final controller = CrossSearchController(
        engine: _StubFanOut(controllers.add),
        set: [_ref(0)],
      );

      controller.onQueryChanged('naruto');
      async.elapse(const Duration(milliseconds: 500));
      controllers.first.add(_leg(0));

      // Retyping before the window elapses: the first run's merge must not
      // land on top of the second run's empty list.
      controller.onQueryChanged('bleach');
      async.elapse(const Duration(milliseconds: 500));

      expect(controller.merged, isEmpty);

      controller.dispose();
    });
  });

  test('the next pages are asked for five at a time', () {
    fakeAsync((async) {
      late StreamController<ProviderSearchResult> out;
      final engine = _PagingFanOut((c) => out = c);
      final controller = CrossSearchController(
        engine: engine,
        set: [for (var i = 0; i < 12; i++) _ref(i)],
      );
      controller.onQueryChanged('naruto');
      async.elapse(const Duration(milliseconds: 500));
      for (var i = 0; i < 12; i++) {
        out.add(_leg(i, totalPages: 2));
      }
      out.close();
      async.elapse(const Duration(milliseconds: 300));

      controller.loadMore();
      async.elapse(Duration.zero);
      expect(engine.pending, hasLength(5), reason: 'as many as a search asks');

      // One that hangs holds up nobody but itself.
      var answered = 1;
      while (answered < engine.pending.length) {
        final i = answered++;
        engine.pending[i].complete(
          ProviderSearchResult(
            provider: _ref(i),
            items: [_item(100 + i)],
            status: ProviderSearchStatus.ok,
            page: 2,
            totalPages: 2,
          ),
        );
        async.elapse(Duration.zero);
      }
      expect(engine.pending, hasLength(12));
      async.elapse(const Duration(milliseconds: 300));
      expect(controller.totalItems, 23);
      expect(controller.loadingMore, isTrue);

      engine.pending.first.complete(_leg(0, page: 2, totalPages: 2));
      async.elapse(Duration.zero);
      expect(controller.loadingMore, isFalse);
      controller.dispose();
    });
  });

  group('an abandoned run cannot write itself back', () {
    /// A controller holding one source that has a second page waiting, with a
    /// `loadMore` already in flight.
    (CrossSearchController, _PagingFanOut) started(FakeAsync async) {
      late StreamController<ProviderSearchResult> out;
      final engine = _PagingFanOut((c) => out = c);
      final controller = CrossSearchController(
        engine: engine,
        set: [_ref(0)],
      );
      controller.onQueryChanged('naruto');
      async.elapse(const Duration(milliseconds: 500));
      out.add(_leg(0, totalPages: 2));
      out.close();
      async.elapse(const Duration(milliseconds: 300));
      expect(controller.merged, hasLength(1));

      controller.loadMore();
      async.elapse(Duration.zero);
      expect(engine.pending, hasLength(1), reason: 'paging is in flight');
      return (controller, engine);
    }

    test('a new query takes the results and the Load more button with it', () {
      // The sequence from the report: search "naruto", tap Load more, type
      // something else. The screen blanked and then, a second later, repainted
      // the Naruto cards under the new query — and the loop that was still
      // going asked each old source for page 2 of the NEW query and appended
      // those rows to the old leg, so one card list held two searches.
      fakeAsync((async) {
        final (controller, engine) = started(async);

        controller.onQueryChanged('bleach');
        engine.pending.first.complete(_leg(0, page: 2, totalPages: 2));
        async.elapse(const Duration(milliseconds: 600));

        expect(controller.merged, isEmpty);
        expect(
          controller.loadingMore,
          isFalse,
          reason: 'a flag the superseded run will never clear leaves Load more '
              'disabled for the rest of the session',
        );
        expect(
          engine.queries,
          ['naruto'],
          reason: 'the paging loop must not carry on into the new query',
        );

        controller.dispose();
      });
    });

    test('and so does changing the source set', () {
      fakeAsync((async) {
        final (controller, engine) = started(async);

        controller.setProviderSet([_ref(1)]);
        engine.pending.first.complete(_leg(0, page: 2, totalPages: 2));
        async.elapse(const Duration(milliseconds: 600));

        expect(
          controller.merged.map((m) => m.primaryProvider.id),
          isNot(contains('p0')),
          reason: 'rows from a source that was switched off',
        );
        expect(controller.loadingMore, isFalse);

        controller.dispose();
      });
    });
  });

  group('a run reports itself once', () {
    // Per run, not per leg: a leg-level event on a sixty-source search is sixty
    // events describing one action. And until this existed there was no way to
    // answer whether all-source search finds anything on real devices, because
    // AnalyticsProp.surface only ever carried one value.
    test('one event for the whole fan-out, with counts and no query', () {
      fakeAsync((async) {
        late StreamController<ProviderSearchResult> out;
        final analytics = _Analytics();
        final controller = CrossSearchController(
          engine: _StubFanOut((c) => out = c),
          set: [_ref(0), _ref(1), _ref(2)],
          analytics: analytics,
        );

        controller.onQueryChanged('naruto');
        async.elapse(const Duration(milliseconds: 500));
        out.add(_leg(0));
        out.add(_leg(1));
        async.elapse(const Duration(milliseconds: 300));
        expect(analytics.events, isEmpty, reason: 'the run is not finished');

        out.close();
        async.elapse(const Duration(milliseconds: 10));

        expect(analytics.events, hasLength(1));
        final (event, props) = analytics.events.single;
        expect(event, AnalyticsEvent.searchRan);
        expect(props[AnalyticsProp.surface], 'cross_source');
        expect(props[AnalyticsProp.resultCount], 2);
        expect(props[AnalyticsProp.sourceCount], 2);
        expect(props[AnalyticsProp.kind], '2/3');
        expect(
          props.values.whereType<String>(),
          isNot(contains('naruto')),
          reason: 'counts only, never what was searched for',
        );

        controller.dispose();
      });
    });

    test('a run that merged nothing is reported as empty', () {
      fakeAsync((async) {
        late StreamController<ProviderSearchResult> out;
        final analytics = _Analytics();
        final controller = CrossSearchController(
          engine: _StubFanOut((c) => out = c),
          set: [_ref(0)],
          analytics: analytics,
        );

        controller.onQueryChanged('naruto');
        async.elapse(const Duration(milliseconds: 500));
        out.close();
        async.elapse(const Duration(milliseconds: 10));

        expect(analytics.events.single.$1, AnalyticsEvent.searchEmpty);

        controller.dispose();
      });
    });
  });
}
