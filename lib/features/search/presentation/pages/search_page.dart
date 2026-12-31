import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import '../widgets/catalogue_discovery_sheet.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/navigation/nav_controller.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/tv/tv.dart';
import 'package:soplay/features/search/presentation/blocs/search_bloc.dart';
import 'package:soplay/features/search/presentation/widgets/voice_search_button.dart';
import 'package:soplay/core/widgets/app_chip.dart';
import 'package:soplay/features/search/presentation/widgets/search_filter_sheet.dart';
import 'package:soplay/features/search/presentation/widgets/search_header.dart';
import 'package:soplay/features/search/presentation/widgets/search_result_card.dart';
import 'package:soplay/features/search/presentation/widgets/search_state_views.dart';

class SearchPage extends StatelessWidget {
  const SearchPage({super.key});

  @override
  Widget build(BuildContext context) => const _SearchView();
}

class _SearchView extends StatefulWidget {
  const _SearchView();

  @override
  State<_SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<_SearchView> {
  final _controller = TextEditingController();
  late final _focus = FocusNode(
    onKeyEvent: isDesktopPlatform ? _onFieldKey : null,
  );
  final _resultsKey = GlobalKey();
  final _scrollController = ScrollController();

  /// The scroll the header answers to: its fold, and a pull past the top.
  final _headerScroll = ValueNotifier<double>(0);
  double _foldRange = 0;
  final _voiceKey = GlobalKey<VoiceSearchButtonState>();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    // Coming back to the tab: the bloc still holds the last query, so the box
    // must show it instead of looking empty over a full grid of results. The
    // bloc loads itself, so re-entering the tab never clears the results.
    _controller.text = context.read<SearchBloc>().state.criteria.text;
    if (isDesktopPlatform) {
      _caretAsked.addListener(_takeCaret);
      _takeCaret();
    }
  }

  late final ValueNotifier<bool> _caretAsked =
      getIt<NavController>().searchCaret;

  void _takeCaret() {
    if (!_caretAsked.value) return;
    // After the frame that shows this tab: a hidden one cannot be focused.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _caretAsked.value = false;
      _focus.requestFocus();
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      );
    });
    // Asked on this very page, nothing else would draw one.
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  void dispose() {
    if (isDesktopPlatform) _caretAsked.removeListener(_takeCaret);
    _controller.dispose();
    _focus.dispose();
    _scrollController.dispose();
    _headerScroll.dispose();
    super.dispose();
  }

  /// Down from the field into what it found; from there the arrows walk the
  /// cards by themselves.
  KeyEventResult _onFieldKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowDown) {
      return KeyEventResult.ignored;
    }
    final card = _firstCard();
    if (card == null) return KeyEventResult.ignored;
    card.requestFocus();
    return KeyEventResult.handled;
  }

  FocusNode? _firstCard() {
    final results = _resultsKey.currentContext;
    if (results == null) return null;
    final ltr = Directionality.of(context) == ui.TextDirection.ltr;
    FocusNode? first;
    for (final node in FocusScope.of(results).traversalDescendants) {
      if (node.context?.findAncestorWidgetOfExactType<SearchResultCard>() ==
          null) {
        continue;
      }
      final (here, best) = (node.rect, first?.rect);
      if (best == null ||
          here.top < best.top - 1 ||
          (here.top <= best.top + 1 &&
              (ltr ? here.left < best.left : here.right > best.right))) {
        first = node;
      }
    }
    return first;
  }

  /// Enter with the answers already there opens the first of them; before
  /// that it asks at once instead of waiting for the typing to stop.
  void _onEnter(String query) {
    final bloc = context.read<SearchBloc>();
    final text = query.trim();
    final state = bloc.state;
    if (isDesktopPlatform &&
        text.isNotEmpty &&
        state.status == SearchStatus.loaded &&
        state.items.isNotEmpty &&
        state.criteria.text.trim() == text) {
      openSearchResult(context, state.items.first, 0);
      return;
    }
    bloc.add(SearchSubmitted(query));
  }

  void _onScroll() {
    // Past the fold the header stands still, so nothing is told.
    _headerScroll.value = _scrollController.offset.clamp(-140.0, _foldRange);

    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 300) {
      context.read<SearchBloc>().add(const SearchLoadMore());
    }
  }

  /// Leaves the header open or folded, never half way.
  bool _onScrollEnd(ScrollEndNotification end) {
    if (end.depth != 0) return false;
    final pos = _scrollController.position;
    final half = pos.pixels > 0 && pos.pixels < _foldRange;
    if (!half) return false;
    final folds =
        pos.pixels > _foldRange / 2 && pos.maxScrollExtent >= _foldRange;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (_scrollController.position.isScrollingNotifier.value) return;
      final to = folds ? _foldRange : 0.0;
      if (MediaQuery.disableAnimationsOf(context)) {
        _scrollController.jumpTo(to);
      } else {
        _scrollController.animateTo(
          to,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
    return false;
  }

  /// Another question starts at its first answer, the header as it was.
  void _toFirstResult() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.offset > _foldRange) {
      _scrollController.jumpTo(_foldRange);
    }
  }

  void _maybeAutoFill(SearchState state) {
    if (!isDesktopPlatform) return;
    if (state.status != SearchStatus.loaded ||
        !state.hasMore ||
        state.isLoadingMore) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (_scrollController.position.maxScrollExtent <= 0) {
        context.read<SearchBloc>().add(const SearchLoadMore());
      }
    });
  }

  /// Torrent streaming is Android-only — the engine is a native Android
  /// library with no iOS or desktop build. The option is hidden rather than
  /// shown and failing.
  static bool get _torrentsAvailable =>
      !kStoreEdition && !kIsWeb && Platform.isAndroid;

  void _openTorrents(String query) {
    // The query travels with it, so the torrent search opens already looking
    // for the same thing rather than making the user type it a second time.
    context.push('/torrents', extra: query);
  }

  /// Pull to refresh: the same retry the error views offer, on the gesture
  /// every other tab already answers.
  Future<void> _refresh() async {
    HapticFeedback.lightImpact();
    final bloc = context.read<SearchBloc>();
    bloc.add(const SearchRetry());
    if (bloc.state.criteria.isEmpty) {
      // The landing, not a result set. Nothing here runs a request the screen
      // can watch — the genres and the recents reload in place, and where
      // neither changed the bloc emits nothing at all — so waiting on a state
      // change would hold the spinner until the timeout. It gets long enough
      // to finish its own animation instead.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      return;
    }
    // The spinner has to outlive the request, not the dispatch. Adding an
    // event returns on the next microtask, so without this the indicator
    // snapped shut before the source had been asked anything and the pull read
    // as having done nothing. The ceiling is there because a source that never
    // answers must not leave the spinner up for good.
    //
    // Two ways this wait can end without a settled state, and both have to end
    // it quietly: RefreshIndicator does not guard the future it is given, so
    // anything thrown here surfaces as an unhandled async error rather than as
    // a failed refresh. `timeout` covers the bloc that never answers; `orElse`
    // covers the bloc that is CLOSED mid-pull — switching provider, or leaving
    // the tab while the spinner is up, ends the stream with no match at all,
    // and a bare `firstWhere` completes that with a StateError.
    await bloc.stream
        .firstWhere(
          (s) =>
              s.status != SearchStatus.loading &&
              s.status != SearchStatus.refreshing,
          orElse: () => bloc.state,
        )
        .timeout(const Duration(seconds: 20), onTimeout: () => bloc.state);
  }

  void _clearSearch() {
    _controller.clear();
    context.read<SearchBloc>().add(const SearchQueryChanged(''));
  }

  void _runQuery(String query) {
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    context.read<SearchBloc>().add(SearchSubmitted(query));
  }

  void _openCrossSearch([String? query]) {
    final q = (query ?? _controller.text).trim();
    context.push('/cross-search', extra: q.isEmpty ? null : q);
  }

  void _openFilter() {
    final bloc = context.read<SearchBloc>();
    final kind = bloc.catalogueKind;
    if (kind != null) {
      showAdaptiveModal<void>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (_) => CatalogueDiscoverySheet(
          kind: kind,
          loadGenres: bloc.discoveryGenres,
          genres: bloc.state.genres,
          initial: bloc.state.criteria.filters,
          onApply: (filters) {
            _controller.clear();
            bloc.add(SearchDiscoverySelected(filters));
          },
        ),
      );
      return;
    }
    showAdaptiveModal<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => SearchFilterSheet(
        initialSelection: SearchFilterSelection(
          genre: bloc.state.criteria.genre,
        ),
        genres: bloc.state.genres,
        // Always dispatch: a genre picked or cleared while text is in the box
        // used to change nothing but the button's active dot.
        onApply: (selection) {
          // The box has to agree with what the screen is about to show.
          // Picking a genre BROWSES that genre — the server's search takes a
          // query or nothing, never both — and the bloc drops the pending text
          // accordingly. It did not touch this controller, so the field went on
          // reading "naruto" over a grid of the whole genre, which reads as the
          // filter having ignored the query rather than replaced it.
          if (selection.genre.trim().isNotEmpty) _controller.clear();
          bloc.add(SearchGenreSelected(selection.genre));
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    final page = Scaffold(
      backgroundColor: AppColors.background,
      body: BlocListener<SearchBloc, SearchState>(
        listenWhen: (a, b) => a.criteria != b.criteria,
        listener: (_, _) => _toFirstResult(),
        child: BlocConsumer<SearchBloc, SearchState>(
          listener: (context, state) => _maybeAutoFill(state),
          builder: (context, state) => LayoutBuilder(
            builder: (context, constraints) {
              final metrics = SearchHeaderMetrics.of(context, topPad: topPad);
              // A remote moves focus without scrolling past a header that
              // covers the page, so on a TV it stands above it, open.
              if (isTvPlatform) {
                return Column(
                  children: [
                    _header(state, topPad: topPad, progress: 0),
                    Expanded(child: _content(state, 0, bottomPad)),
                  ],
                );
              }
              if (isDesktopPlatform) {
                return Column(
                  children: [
                    _header(state, topPad: topPad, progress: 1),
                    Expanded(
                      child: KeyedSubtree(
                        key: _resultsKey,
                        child: _content(state, 0, bottomPad),
                      ),
                    ),
                  ],
                );
              }
              // A phone on its side has no room for the open header.
              final open = constraints.maxHeight >= metrics.expanded * 2;
              _foldRange = open ? metrics.range : 0;
              return Stack(
                children: [
                  Positioned.fill(
                    child: NotificationListener<ScrollEndNotification>(
                      onNotification: _onScrollEnd,
                      child: _content(
                        state,
                        open ? metrics.expanded : metrics.collapsed,
                        bottomPad,
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: ValueListenableBuilder<double>(
                      valueListenable: _headerScroll,
                      builder: (_, scroll, _) => _header(
                        state,
                        topPad: topPad,
                        progress: open ? scroll / metrics.range : 1,
                        stretch: math.max(0, -scroll),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    if (!isTvPlatform) return page;
    // The remote's search or voice key starts voice search from anywhere on
    // this page, the text field included.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent || !TvKeys.isVoiceSearch(event.logicalKey)) {
          return KeyEventResult.ignored;
        }
        _voiceKey.currentState?.start();
        return KeyEventResult.handled;
      },
      child: page,
    );
  }

  Widget _header(
    SearchState state, {
    required double topPad,
    required double progress,
    double stretch = 0,
  }) {
    final bloc = context.read<SearchBloc>();
    final catalogue = bloc.catalogueKind != null;
    return SearchStickyHeader(
      progress: progress,
      stretch: stretch,
      topPad: topPad,
      controller: _controller,
      focus: _focus,
      hasActiveFilter:
          state.criteria.genre.isNotEmpty || state.criteria.filters.isNotEmpty,
      showFilter: state.hasGenres || catalogue,
      onFilterTap: _openFilter,
      onTorrentTap: _torrentsAvailable
          ? () => _openTorrents(_controller.text)
          : null,
      onMultiSearchTap: kStoreEdition ? null : _openCrossSearch,
      onQueryChanged: (q) => bloc.add(SearchQueryChanged(q)),
      onSubmitted: _onEnter,
      onClear: _clearSearch,
      // What is heard fills the field; only the finished phrase is searched.
      // Searching every partial ran a whole search for "attack on" and kept
      // it among the recent ones.
      voiceButton: VoiceSearchButton(
        key: _voiceKey,
        onText: (t) {
          _controller.text = t;
          _controller.selection = TextSelection.collapsed(offset: t.length);
        },
        onSubmit: _runQuery,
      ),
    );
  }

  Widget _sorts(SearchState state) {
    final bloc = context.read<SearchBloc>();
    final filters = state.criteria.filters;
    return AppChipRow(
      chips: [
        for (final (sort, label) in const [
          ('popular', 'popular'),
          ('rating', 'highest'),
          ('newest', 'newest'),
        ])
          AppChip(
            label: 'search.discovery.$label'.tr(),
            selected: filters['sort'] == sort,
            onTap: () {
              _controller.clear();
              bloc.add(SearchDiscoverySelected({...filters, 'sort': sort}));
            },
          ),
        if (filters.isNotEmpty)
          AppChip(
            label: 'search.clear_filter'.tr(),
            onTap: () => bloc.add(const SearchGenreSelected('')),
          ),
      ],
    );
  }

  Widget _content(SearchState state, double headerHeight, double bottomPad) {
    final bloc = context.read<SearchBloc>();
    return SearchContentView(
      state: state,
      leading: bloc.catalogueKind == null ? null : _sorts(state),
      scrollController: _scrollController,
      topPad: headerHeight,
      bottomPad: bottomPad,
      onRetry: () => bloc.add(const SearchRetry()),
      onRetryMore: () => bloc.add(const SearchLoadMore(retry: true)),
      onRefresh: _refresh,
      onSuggestion: _runQuery,
      onGenre: (genre) => bloc.add(SearchGenreSelected(genre)),
      onRemoveRecent: (query) => bloc.add(SearchRecentRemoved(query)),
      onClearRecents: () => bloc.add(const SearchRecentsCleared()),
      onTryAllSources: kStoreEdition
          ? null
          : () => _openCrossSearch(state.criteria.text),
      onSearchTorrents: _torrentsAvailable
          ? () => _openTorrents(state.criteria.text)
          : null,
    );
  }
}
