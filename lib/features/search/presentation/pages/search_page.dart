import 'dart:io';
import 'package:easy_localization/easy_localization.dart';
import '../widgets/catalogue_discovery_sheet.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/tv/tv.dart';
import 'package:soplay/features/search/presentation/blocs/search_bloc.dart';
import 'package:soplay/features/search/presentation/widgets/voice_search_button.dart';
import 'package:soplay/features/search/presentation/widgets/search_filter_sheet.dart';
import 'package:soplay/features/search/presentation/widgets/search_header.dart';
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
  final _focus = FocusNode();
  final _scrollController = ScrollController();
  final _blurProgress = ValueNotifier<double>(0);
  final _voiceKey = GlobalKey<VoiceSearchButtonState>();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    // Coming back to the tab: the bloc still holds the last query, so the box
    // must show it instead of looking empty over a full grid of results. The
    // bloc loads itself, so re-entering the tab never clears the results.
    _controller.text = context.read<SearchBloc>().state.criteria.text;
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    _scrollController.dispose();
    _blurProgress.dispose();
    super.dispose();
  }

  void _onScroll() {
    final next = (_scrollController.offset / 80).clamp(0.0, 1.0);
    if ((next - _blurProgress.value).abs() >= 0.015) {
      _blurProgress.value = next;
    }

    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 300) {
      context.read<SearchBloc>().add(const SearchLoadMore());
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
      body: BlocConsumer<SearchBloc, SearchState>(
        listener: (context, state) => _maybeAutoFill(state),
        builder: (context, state) => LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxHeight * 0.6,
                ),
                child: SingleChildScrollView(
                  child: ValueListenableBuilder<double>(
                    valueListenable: _blurProgress,
                    builder: (context, progress, _) => SearchStickyHeader(
                      progress: progress,
                      topPad: topPad,
                      controller: _controller,
                      focus: _focus,
                      hasActiveFilter:
                          state.criteria.genre.isNotEmpty ||
                          state.criteria.filters.isNotEmpty,
                      showFilter:
                          state.hasGenres ||
                          context.read<SearchBloc>().catalogueKind != null,
                      onFilterTap: _openFilter,
                      onTorrentTap: _torrentsAvailable
                          ? () => _openTorrents(_controller.text)
                          : null,
                      onMultiSearchTap: kStoreEdition ? null : _openCrossSearch,
                      onQueryChanged: (q) =>
                          context.read<SearchBloc>().add(SearchQueryChanged(q)),
                      onSubmitted: (q) =>
                          context.read<SearchBloc>().add(SearchSubmitted(q)),
                      onClear: _clearSearch,
                      voiceButton: VoiceSearchButton(
                        key: _voiceKey,
                        // Partial results land in the field as they are heard
                        // and nowhere else. This used to dispatch
                        // SearchQueryChanged with every partial, which arms the
                        // 450ms search debounce and the suggestion fetch — so
                        // any pause longer than that mid-sentence ran a
                        // complete search for a fragment like "attack on", and
                        // a successful one wrote that fragment into recent
                        // searches. `onSubmit` below is the only thing that
                        // runs a query, which is what the old comment here
                        // already claimed.
                        onText: (t) {
                          _controller.text = t;
                          _controller.selection = TextSelection.collapsed(
                            offset: t.length,
                          );
                        },
                        onSubmit: _runQuery,
                      ),
                    ),
                  ),
                ),
              ),
              if (context.read<SearchBloc>().catalogueKind != null)
                SizedBox(
                  height: 52,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          avatar: const Icon(Icons.tune, size: 18),
                          label: Text(
                            'search.discovery.${state.criteria.filters.isEmpty ? 'title' : 'active'}'
                                .tr(),
                          ),
                          onPressed: _openFilter,
                        ),
                      ),
                      for (final entry in const {
                        'popular': 'popular',
                        'rating': 'highest',
                        'newest': 'newest',
                      }.entries)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text('search.discovery.${entry.value}'.tr()),
                            selected:
                                state.criteria.filters['sort'] == entry.key,
                            onSelected: (_) {
                              _controller.clear();
                              context.read<SearchBloc>().add(
                                SearchDiscoverySelected({
                                  ...state.criteria.filters,
                                  'sort': entry.key,
                                }),
                              );
                            },
                          ),
                        ),
                      if (state.criteria.filters.isNotEmpty)
                        ActionChip(
                          label: Text('search.clear_filter'.tr()),
                          onPressed: () => context.read<SearchBloc>().add(
                            const SearchGenreSelected(''),
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: SearchContentView(
                  state: state,
                  scrollController: _scrollController,
                  topPad: 0,
                  bottomPad: bottomPad,
                  onRetry: () =>
                      context.read<SearchBloc>().add(const SearchRetry()),
                  onRetryMore: () => context.read<SearchBloc>().add(
                    const SearchLoadMore(retry: true),
                  ),
                  onRefresh: _refresh,
                  onSuggestion: _runQuery,
                  onGenre: (genre) => context.read<SearchBloc>().add(
                    SearchGenreSelected(genre),
                  ),
                  onRemoveRecent: (query) => context.read<SearchBloc>().add(
                    SearchRecentRemoved(query),
                  ),
                  onClearRecents: () => context.read<SearchBloc>().add(
                    const SearchRecentsCleared(),
                  ),
                  onTryAllSources: kStoreEdition
                      ? null
                      : () => _openCrossSearch(state.criteria.text),
                  onSearchTorrents: _torrentsAvailable
                      ? () => _openTorrents(state.criteria.text)
                      : null,
                ),
              ),
            ],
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
}
