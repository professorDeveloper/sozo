import 'dart:async';
import 'dart:collection';
import '../../domain/repositories/search_repository.dart';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/core/analytics/analytics.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/search/data/search_recents_store.dart';
import 'package:soplay/features/search/data/title_suggestion_service.dart';
import 'package:soplay/features/search/domain/entities/genre_entity.dart';
import 'package:soplay/features/search/domain/entities/search_entity.dart';
import 'package:soplay/features/search/domain/usecases/genre_usecase.dart';
import 'package:soplay/features/search/domain/services/search_relevance.dart';
import 'package:soplay/features/search/domain/usecases/search_usecase.dart';
import 'package:soplay/features/search/presentation/blocs/search_query_policy.dart';
import 'package:soplay/features/sources/domain/source_failure.dart';

part 'search_event.dart';
part 'search_state.dart';

/// Single-source search.
///
/// Every handler that awaits carries the run token: a response that lands after
/// a newer run has started is dropped instead of overwriting it. Genres are a
/// field on the state, not a state of their own, so a failed genres fetch can
/// never repaint the results as a network error.
class SearchBloc extends Bloc<SearchEvent, SearchState> {
  final SearchUseCase _searchUseCase;
  final GenreUseCase _genreUseCase;
  final SearchRecentsStore _recents;

  /// Null in tests and wherever the app is built without it — every use is
  /// guarded, because an absent autocomplete is a missing convenience and a
  /// crashing one is a broken search field.
  final TitleSuggestionService? _suggestions;

  final QueryDebouncer _debouncer = QueryDebouncer();

  /// Stamps each suggestion lookup, so an answer for a query the box has moved
  /// on from is dropped instead of replacing a better list with a staler one.
  int _suggestToken = 0;

  int _runToken = 0;
  int _genreToken = 0;

  /// What is in the box right now. Kept off the state on purpose: a keystroke
  /// must not rebuild the results grid.
  String _pendingText = '';

  /// The last few answered pages, so retyping a query does not refetch it.
  ///
  /// Backspacing to a previous query is the ordinary way people search: type
  /// "naruto shippuden", find it too narrow, delete back to "naruto". Both
  /// runs are seconds apart and the second one cost a full round trip to a
  /// source that can take several seconds to answer, for a result set that was
  /// on screen a moment earlier. [CrossSearchController] has cached its runs
  /// all along; single-source always refetched.
  ///
  /// Cleared on [SearchLoad] rather than keyed by provider and content mode.
  /// That event is dispatched precisely when the source changes, which is also
  /// the only way the content mode changes, and clearing is the version of this
  /// that cannot serve one provider's page under another provider's name — a
  /// key is only as good as the fields somebody remembered to put in it, and
  /// the bloc cannot see the provider at all.
  static const int _cacheEntries = 8;

  /// Short enough that a source which has just started working is not hidden
  /// behind its own failure, long enough to cover going back and forth over a
  /// couple of queries.
  static const Duration _cacheTtl = Duration(seconds: 90);
  final LinkedHashMap<String, _CachedPage> _pageCache = LinkedHashMap();

  /// Everything that decides what a page contains, bar the page number.
  static String _cachePrefix(SearchCriteria criteria) {
    final filters = [
      for (final k in criteria.filters.keys.toList()..sort())
        '$k=${criteria.filters[k]}',
    ].join('&');
    return '${criteria.text}|${criteria.genre}|$filters|';
  }

  static String _cacheKey(SearchCriteria criteria, int page) =>
      '${_cachePrefix(criteria)}$page';

  SearchEntity? _cached(SearchCriteria criteria, int page) {
    final key = _cacheKey(criteria, page);
    final hit = _pageCache[key];
    if (hit == null) return null;
    if (DateTime.now().difference(hit.at) > _cacheTtl) {
      _pageCache.remove(key);
      return null;
    }
    return hit.data;
  }

  void _remember(SearchCriteria criteria, int page, SearchEntity data) {
    final key = _cacheKey(criteria, page);
    // Removed first so re-inserting moves it to the end: LinkedHashMap keeps
    // insertion order, which is what makes the eviction below least-recent.
    _pageCache.remove(key);
    _pageCache[key] = _CachedPage(at: DateTime.now(), data: data);
    while (_pageCache.length > _cacheEntries) {
      _pageCache.remove(_pageCache.keys.first);
    }
  }

  SearchBloc({
    required SearchUseCase searchUseCase,
    required GenreUseCase genreUseCase,
    SearchRecentsStore? recentsStore,
    TitleSuggestionService? suggestions,
  }) : _searchUseCase = searchUseCase,
       _genreUseCase = genreUseCase,
       _recents = recentsStore ?? SearchRecentsStore(),
       _suggestions = suggestions,
       super(const SearchState()) {
    on<SearchLoad>(_onLoad);
    on<SearchQueryChanged>(_onQueryChanged);
    on<SearchSubmitted>(_onSubmitted);
    on<SearchDiscoverySelected>((event, emit) {
      if (catalogueKind == null) return;
      _debouncer.reset();
      _pendingText = '';
      ++_suggestToken;
      add(
        _SearchRun(
          SearchCriteria(
            filters: Map.unmodifiable({'sort': 'popular', ...event.filters}),
          ),
        ),
      );
    });
    on<SearchGenreSelected>(_onGenreSelected);
    on<_SearchRun>(_onRun);
    on<SearchLoadMore>(_onLoadMore);
    on<SearchRetry>(_onRetry);
    on<SearchRecentRemoved>(_onRecentRemoved);
    on<SearchRecentsCleared>(_onRecentsCleared);
    on<SearchSuggestionsUpdated>(_onSuggestionsUpdated);

    add(const SearchLoad());
  }

  Future<void> _onLoad(SearchLoad event, Emitter<SearchState> emit) async {
    final genreToken = ++_genreToken;
    ++_runToken;
    _debouncer.reset();
    // A different source answers the same question differently, so none of the
    // cached pages belong to it.
    _pageCache.clear();

    // Genres belong to the provider that is being left behind, and so do the
    // results; the text in the box does not.
    final criteria = SearchCriteria(text: state.criteria.text);
    emit(
      state.copyWith(
        criteria: criteria,
        status: criteria.isEmpty ? SearchStatus.idle : SearchStatus.loading,
        items: const [],
        page: 1,
        totalPages: 1,
        isLoadingMore: false,
        genres: const [],
        genresLoading: true,
        genresFailed: false,
        recent: _recents.load(),
        clearError: true,
      ),
    );

    if (criteria.isNotEmpty) add(_SearchRun(criteria));

    final result = await _genreUseCase();
    if (genreToken != _genreToken || isClosed) return;
    emit(
      state.copyWith(
        genres: result.isSuccess ? result.getOrNull()! : const [],
        genresLoading: false,
        genresFailed: result.isError,
      ),
    );
  }

  void _onQueryChanged(SearchQueryChanged event, Emitter<SearchState> emit) {
    final q = SearchQueryPolicy.normalize(event.query);
    _pendingText = q;

    // Suggestions are NOT armed here any more; see [_fetchSuggestions]. They
    // are still cleared, because chips for a prefix the reader has backspaced
    // away are worse than none.
    if (q.length < 2 && state.suggestions.isNotEmpty) {
      ++_suggestToken;
      add(const SearchSuggestionsUpdated('', []));
    }

    if (q.isEmpty) {
      _debouncer.reset();
      ++_runToken;
      final criteria = state.criteria.copyWith(text: '');
      if (criteria.isEmpty) {
        emit(
          state.copyWith(
            criteria: criteria,
            status: SearchStatus.idle,
            items: const [],
            page: 1,
            totalPages: 1,
            isLoadingMore: false,
            recent: _recents.load(),
            clearError: true,
          ),
        );
      } else {
        add(_SearchRun(criteria));
      }
      return;
    }

    _debouncer.schedule(q, (value) {
      if (isClosed) return;
      // Same reason as _onGenreSelected: the two cannot be combined, so the
      // one the user just acted on wins.
      add(_SearchRun(SearchCriteria(text: value, genre: '')));
    });
  }

  /// Asks for suggestions for [q], cancelling any request for an older prefix.
  ///
  /// Fire-and-forget: nothing awaits this, and the answer arrives as an event
  /// carrying the query it was for, so an answer for "naru" that lands after
  /// the user reached "naruto shi" is discarded instead of replacing a better
  /// list with a staler one.
  ///
  /// ## Why this is no longer on the keystroke
  ///
  /// It used to run on a 250ms timer from every [SearchQueryChanged], and that
  /// timer cost an AniList GraphQL query plus, in video mode, a real
  /// `/contents/search` provider scrape — two network calls per typing pause.
  /// Nothing on screen shows a suggestion list while typing: `state.suggestions`
  /// is read only by the empty view and the weak-results banner, both of which
  /// appear after a run has finished. So the eager fetch paid for a list that
  /// could not be seen until the one moment it is now fetched for.
  ///
  /// The 250ms debounce went with it. It existed to get the list on screen
  /// while the reader was still typing; from here there is nothing left to beat
  /// and a timer would only delay the recovery affordance under an empty grid.
  void _fetchSuggestions(String q) {
    final service = _suggestions;
    if (service == null || q.length < 2) return;
    final token = ++_suggestToken;
    unawaited(() async {
      // Read at call time, not at construction: this bloc lives for the whole
      // session and the mode switches under it.
      final titles = await service.suggest(
        q,
        mode: ContentMode.fromId(getIt<HiveService>().getContentMode()),
      );
      if (isClosed || token != _suggestToken) return;
      // Emitted even when empty. Returning early on `titles.isEmpty` left the
      // PREVIOUS query's suggestions in place, and the only thing that ever
      // cleared them was typing fewer than two characters — so a search for
      // something with no suggestions showed "Did you mean" chips for a query
      // the reader had moved on from, offering titles that have nothing to do
      // with what they asked.
      add(SearchSuggestionsUpdated(q, titles));
    }());
  }

  void _onSuggestionsUpdated(
    SearchSuggestionsUpdated event,
    Emitter<SearchState> emit,
  ) {
    // The box may have moved on or been cleared while the lookup was in flight.
    if (event.query.isNotEmpty && event.query != _pendingText) return;
    emit(state.copyWith(suggestions: event.suggestions));
  }

  void _onSubmitted(SearchSubmitted event, Emitter<SearchState> emit) {
    _pendingText = SearchQueryPolicy.normalize(event.query);
    _debouncer.runNow(_pendingText, (value) {
      if (isClosed) return;
      // Text and genre do not compose — see [_onGenreSelected] — and `_fetch`
      // enforces that by taking whichever is set, silently preferring the
      // text. `copyWith` kept the active genre alive, so pressing the keyboard
      // Search key with a filter chip on ran a PLAIN text search underneath a
      // chip that said it was filtered. Typing the same query and waiting for
      // the debounce did the right thing, because `_onQueryChanged` builds a
      // genre-less criteria. Two ways to run the same search, two answers.
      add(_SearchRun(SearchCriteria(text: value)));
    });
  }

  void _onGenreSelected(SearchGenreSelected event, Emitter<SearchState> emit) {
    _debouncer.reset();
    // Genre and text do not compose: the server's /contents/search takes only
    // q, page and provider, so a genre sent alongside a query is dropped on the
    // floor and the user gets a plain text search under an active filter chip.
    // Picking a genre therefore browses that genre instead.
    final genre = event.genre.trim();
    if (genre.isNotEmpty) _pendingText = '';
    final text = genre.isNotEmpty
        ? ''
        : (SearchQueryPolicy.runnable(_pendingText) ? _pendingText : '');
    final criteria = SearchCriteria(text: text, genre: genre);
    if (criteria.isEmpty) {
      ++_runToken;
      emit(
        state.copyWith(
          criteria: criteria,
          status: SearchStatus.idle,
          items: const [],
          page: 1,
          totalPages: 1,
          isLoadingMore: false,
          recent: _recents.load(),
          clearError: true,
        ),
      );
      return;
    }
    add(_SearchRun(criteria));
  }

  Future<void> _onRun(_SearchRun event, Emitter<SearchState> emit) async {
    final token = ++_runToken;
    final criteria = event.criteria;

    // Something is already on screen: keep it and show progress on top of it
    // rather than blanking the grid on every keystroke.
    final keepItems = state.items.isNotEmpty;
    emit(
      state.copyWith(
        criteria: criteria,
        status: keepItems ? SearchStatus.refreshing : SearchStatus.loading,
        isLoadingMore: false,
        weakResults: false,
        clearError: true,
        clearLoadMoreFailure: true,
      ),
    );

    final cached = _cached(criteria, 1);
    final result = cached != null
        ? Success<SearchEntity>(cached)
        : await _fetch(criteria, 1);
    if (token != _runToken || isClosed) return;

    if (result.isError) {
      final raw = result.getErrorOrNull()!.toString();
      _debouncer.forget();
      // The results stay. This handler goes to lengths to keep them on screen
      // during a refresh (see `keepItems` above) and then threw them away the
      // moment one debounced keystroke's request failed — so a single flaky
      // response mid-typing replaced a good grid with an error page. An error
      // over the last good results says the same thing without taking them.
      emit(
        state.copyWith(
          status: SearchStatus.error,
          failure: SourceFailure.of(raw),
        ),
      );
      return;
    }

    final data = result.getOrNull()!;
    if (cached == null) _remember(criteria, 1, data);
    // Remembering the query is a convenience on the idle screen. It sits
    // between a fetch that has already succeeded and the emit that shows what
    // it returned, so anything it throws takes the results down with it — and
    // once did, for every query on every device. Results are not held hostage
    // to it.
    List<String> recent = state.recent;
    if (criteria.text.isNotEmpty) {
      try {
        recent = await _recents.add(criteria.text);
      } catch (_) {}
    }
    if (token != _runToken || isClosed) return;

    // Browsing a genre has no query to be relevant to; the source's own order
    // is the only meaningful one there.
    final query = criteria.text;
    var items = data.items;
    var weak = false;
    if (query.isNotEmpty) {
      // Normalised once for all four calls below. Each of them used to derive
      // the query's token set again from the raw string.
      final scored = ScoredQuery.of(query);
      if (SearchRelevance.looksUnsearchedWith(items, scored)) {
        // A page of rows that answer a different question. Reported as empty,
        // which is both true and the state that offers a way out.
        items = const [];
      } else {
        items = SearchRelevance.rankWith(items, scored);
        // Not empty, but nothing here is the thing that was asked for — the
        // one aliased match this deliberately does not drop, or a source
        // padding a thin result. Either way the user needs the other sources
        // offered, not a grid they have to judge for themselves.
        // Only when the two can be compared at all. Scoring compares letters,
        // so a romaji query against native titles is zero however good the
        // answer was — and this banner is a claim ABOUT the answer. Stapling
        // "nothing here matches" over correct results is worse than saying
        // nothing.
        weak =
            items.isNotEmpty &&
            SearchRelevance.canScoreWith(items, scored) &&
            SearchRelevance.bestScoreWith(items, scored) == 0;
      }
    }

    // Fetched now rather than on the keystroke that led here: "Did you mean"
    // is the one way out of an empty or weak grid, and this is the first moment
    // anything on screen will show it.
    if (query.isNotEmpty && (items.isEmpty || weak)) {
      _fetchSuggestions(query);
    }

    // The search funnel, as counts only — never the query itself. The pair of
    // numbers that matters is how often a search returns nothing useful against
    // how often it returns something, because that is the difference between
    // "the catalogue is thin" and "the search is broken", and until now the
    // only evidence for either was somebody complaining.
    if (query.isNotEmpty) {
      getIt<Analytics>().track(
        items.isEmpty ? AnalyticsEvent.searchEmpty : AnalyticsEvent.searchRan,
        props: {
          AnalyticsProp.resultCount: items.length,
          AnalyticsProp.surface: 'single_source',
          // Weak is its own outcome: the source answered, with the wrong thing.
          if (weak) AnalyticsProp.reason: 'weak',
        },
      );
    }

    emit(
      state.copyWith(
        items: items,
        page: data.page,
        totalPages: data.totalPages,
        status: items.isEmpty ? SearchStatus.empty : SearchStatus.loaded,
        recent: recent,
        weakResults: weak,
        clearError: true,
      ),
    );
  }

  Future<void> _onLoadMore(
    SearchLoadMore event,
    Emitter<SearchState> emit,
  ) async {
    if (state.status != SearchStatus.loaded ||
        state.isLoadingMore ||
        !state.hasMore) {
      return;
    }
    // The scroll listener fires this on every frame within 300px of the
    // bottom. Once a page has failed, that is the difference between one
    // failed request and one per frame for as long as the reader stays there —
    // so the automatic ones are refused until the footer's retry says
    // otherwise.
    if (state.loadMoreFailure != null && !event.retry) return;

    final token = ++_runToken;
    final criteria = state.criteria;
    final nextPage = state.page + 1;
    emit(state.copyWith(isLoadingMore: true, clearLoadMoreFailure: true));

    final result = await _fetch(criteria, nextPage);
    if (token != _runToken || isClosed) return;

    if (result.isError) {
      // Reported rather than swallowed. The spinner used to appear, vanish and
      // leave nothing behind — no new rows, no reason, and every further
      // scroll silently trying again.
      emit(
        state.copyWith(
          isLoadingMore: false,
          loadMoreFailure: SourceFailure.of(
            result.getErrorOrNull()!.toString(),
          ),
        ),
      );
      return;
    }

    final data = result.getOrNull()!;
    final seen = {for (final m in state.items) '${m.provider}::${m.url}'};
    final fresh = <MovieEntity>[
      for (final m in data.items)
        if (seen.add('${m.provider}::${m.url}')) m,
    ];
    // Ranked within the page, appended after it. Sorting the whole list again
    // would reorder cards the user has already scrolled past and is reaching
    // for — a page boundary is the one place reordering is invisible.
    final ranked = criteria.text.isEmpty
        ? fresh
        : SearchRelevance.rank(fresh, criteria.text);
    emit(
      state.copyWith(
        items: [...state.items, ...ranked],
        page: data.page,
        totalPages: data.totalPages,
        isLoadingMore: false,
        clearLoadMoreFailure: true,
      ),
    );
  }

  void _onRetry(SearchRetry event, Emitter<SearchState> emit) {
    _debouncer.reset();
    // Retry and pull-to-refresh both land here, and both mean "ask again".
    // Serving either of them a cached page would make the gesture do nothing
    // visible, which is exactly the complaint that produced the gesture.
    final prefix = _cachePrefix(state.criteria);
    _pageCache.removeWhere((key, _) => key.startsWith(prefix));
    if (state.criteria.isEmpty) {
      add(const SearchLoad());
      return;
    }
    add(_SearchRun(state.criteria));
  }

  Future<void> _onRecentRemoved(
    SearchRecentRemoved event,
    Emitter<SearchState> emit,
  ) async {
    final recent = await _recents.remove(event.query);
    if (isClosed) return;
    emit(state.copyWith(recent: recent));
  }

  Future<void> _onRecentsCleared(
    SearchRecentsCleared event,
    Emitter<SearchState> emit,
  ) async {
    final recent = await _recents.clear();
    if (isClosed) return;
    emit(state.copyWith(recent: recent));
  }

  CatalogueSearchRepository? get _catalogueRepository {
    final repo = _searchUseCase.repository;
    return repo is CatalogueSearchRepository
        ? repo as CatalogueSearchRepository
        : null;
  }

  Future<Result<List<GenreEntity>>> discoveryGenres(String type) =>
      _catalogueRepository!.getDiscoveryGenres(type);
  String? get catalogueKind => _catalogueRepository?.catalogueKind;

  Future<Result<SearchEntity>> _fetch(SearchCriteria criteria, int page) {
    if (criteria.filters.isNotEmpty) {
      return _catalogueRepository!.discover(criteria.filters, page: page);
    }
    if (criteria.text.isNotEmpty) {
      return _searchUseCase(criteria.text, page: page);
    }
    return _genreUseCase.callByGenre(criteria.genre, page: page);
  }

  @override
  Future<void> close() {
    _debouncer.dispose();
    return super.close();
  }
}

/// One answered page, with when it was answered.
class _CachedPage {
  const _CachedPage({required this.at, required this.data});

  final DateTime at;
  final SearchEntity data;
}
