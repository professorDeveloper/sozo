import 'package:soplay/features/detail/presentation/widgets/load_error_text.dart';
import 'package:soplay/core/system/app_dates.dart';
import 'package:soplay/core/format/episode_place.dart';
import 'package:soplay/core/localization/line_height.dart';
import 'package:soplay/features/download/presentation/widgets/download_choice_sheet.dart';
import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/features/notifications/presentation/widgets/notification_priming.dart';
import 'package:soplay/features/detail/presentation/widgets/episode_about_sheet.dart';
import 'package:soplay/features/detail/presentation/widgets/player_engine_sheet.dart';
import 'package:soplay/features/detail/domain/episode_blocks.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/core/glass/glass_surface.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/action_sheet.dart';
import 'package:soplay/features/detail/data/title_prefs_store.dart';
import 'package:soplay/features/detail/data/watched_episodes.dart';
import 'package:soplay/core/tv/tv.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/episode_seasons.dart';
import 'package:soplay/features/detail/domain/history_episode.dart';
import 'package:soplay/features/detail/domain/season_downloads.dart';
import 'package:soplay/features/manga/data/read_chapters.dart';
import 'package:soplay/features/manga/domain/reading/chapter_number.dart';
import 'package:soplay/features/detail/domain/entities/episodes_args.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/detail/domain/entities/player_args.dart';
import 'package:soplay/core/extensions/provider_media_kind.dart';
import 'package:soplay/features/manga/domain/entities/reader_args.dart';
import 'package:soplay/features/download/presentation/widgets/offline_copy_banner.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/download/data/download_batch_queue.dart';
import 'package:soplay/features/download/domain/entities/download_item.dart';
import 'package:soplay/features/download/domain/entities/download_request.dart';
import 'package:soplay/features/download/domain/entities/download_status.dart';
import 'package:soplay/features/download/domain/repositories/download_repository.dart';
import 'package:soplay/features/download/domain/repositories/offline_title_repository.dart';
import 'package:soplay/features/download/domain/usecases/download_request_builder.dart';
import 'package:soplay/features/download/domain/usecases/enqueue_download_usecase.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';
import 'package:soplay/features/download/presentation/download_messages.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/domain/continue_watching.dart';
import 'package:soplay/features/comments/domain/episode_key.dart';
import 'package:soplay/features/comments/domain/repositories/comments_repository.dart';
import 'package:soplay/features/comments/domain/repositories/episode_comments_repository.dart';
import 'package:soplay/features/comments/presentation/widgets/episode_comments_sheet.dart';

/// Focus highlight for the full-width rows on this page.
///
/// The same fill the player's episode, quality and settings rows use
/// (`_kTvFocusFill`, player_page.tv.dart) — those rows and these are the same
/// list to a viewer with a remote, and a row that highlights differently in one
/// of the two places reads as a different kind of thing. It is a fill rather
/// than an outline because a ring on a full-width row dominates the screen from
/// across a room.
///
/// Null off TV, which is what these `InkWell`s passed before, so phone and
/// desktop keep the theme default and render unchanged.
Color? get _kTvRowFocusFill =>
    isTvPlatform ? AppColors.primary.withValues(alpha: 0.22) : null;

enum _EpisodeAction { about, download, comments, toggle, upTo, select }

enum _SelectionAction { download, toggleRead, selectAll, clear }

class EpisodesPage extends StatefulWidget {
  const EpisodesPage({super.key, required this.args});
  final EpisodesArgs args;

  @override
  State<EpisodesPage> createState() => _EpisodesPageState();
}

class _EpisodesPageState extends State<EpisodesPage> {
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<double> _blurProgress = ValueNotifier<double>(0);
  final HistoryService _historyService = getIt<HistoryService>();
  final GetDownloadsUseCase _downloads = getIt<GetDownloadsUseCase>();
  final EnqueueDownloadUseCase _enqueue = getIt<EnqueueDownloadUseCase>();
  final DownloadRequestBuilder _requests = getIt<DownloadRequestBuilder>();
  final DownloadBatchQueue _batches = getIt<DownloadBatchQueue>();

  DownloadTitle get _downloadTitle => DownloadTitle(
    contentUrl: widget.args.contentUrl,
    provider: widget.args.provider,
    title: widget.args.title,
    thumbnail: widget.args.thumbnail,
  );
  late final GetEpisodesUseCase _getEpisodes;

  /// Reading source (manga / manhwa / novel) rather than a video source.
  ///
  /// Resolved through [ProviderMediaKindX] instead of a `mn:` prefix test: a
  /// Mangayomi provider (`my:`) can be manga, novel OR anime under the same
  /// prefix, so only the source's declared item type can answer this.
  bool get _isManga => widget.args.provider.opensReader;

  late List<EpisodeEntity> _episodes;
  late int _page;
  late int _totalPages;
  late int _total;
  late int _size;
  String _sort = 'asc';
  bool _loadingMore = false;
  bool _resorting = false;

  /// Changes whenever [_episodes] is replaced, so that a page asked for before
  /// is not added to a list it does not belong to.
  int _window = 0;

  /// What went wrong last and what tries it again. [atEnd] is for the next
  /// page, which failed at the bottom of the list; everything else was asked
  /// for at the top.
  ({String message, VoidCallback retry, bool atEnd})? _failure;

  /// Whether rows carry a thumbnail. Decided once, from the first page.
  ///
  /// It used to be recomputed on every scroll-load and reassigned on sort and
  /// on jump: one image arriving with page three grew every row above it under
  /// a moving finger, and a jump into a block whose source shipped no stills
  /// shrank them all back. Row height is a layout decision, and a layout
  /// decision that changes mid-scroll throws away the reader's place.
  late final bool _showImages;

  HistoryItem? _historyItem;

  /// Top-level comments per episode key; empty until (and unless) it loads.
  Map<String, int> _commentCounts = const {};

  Future<void> _loadCommentCounts() async {
    if (_isManga || widget.args.offline || widget.args.contentUrl.isEmpty) {
      return;
    }
    if (!getIt.isRegistered<CommentsRepository>()) return;
    final repo = switch (getIt<CommentsRepository>()) {
      final EpisodeCommentsRepository r => r,
      _ => null,
    };
    if (repo == null) return;
    final result = await repo.episodeCounts(
      provider: widget.args.provider,
      contentUrl: widget.args.contentUrl,
    );
    if (!mounted) return;
    if (result case Success(:final value) when value.isNotEmpty) {
      setState(() => _commentCounts = value);
    }
  }

  int _commentCountFor(int i) =>
      _commentCounts[EpisodeKey.of(
        isSerial: true,
        episodeNumber: _episodes[i].episode,
      )] ??
      0;

  Future<void> _openEpisodeComments(EpisodeEntity episode) async {
    await showEpisodeComments(
      context,
      provider: widget.args.provider,
      contentUrl: widget.args.contentUrl,
      episodeKey: EpisodeKey.of(isSerial: true, episodeNumber: episode.episode),
      title: 'player.episode_comments'.tr(
        args: [episodePlaceText(episode.numberLabel)],
      ),
    );
    if (mounted) unawaited(_loadCommentCounts());
  }

  /// Indices picked in multi-select. Empty means normal browsing.
  ///
  /// Downloading a season one tap at a time is the kind of chore that makes
  /// people give up and leave the app open on wifi overnight instead. Picking a
  /// run of episodes and queueing them in one go is the whole point of having a
  /// download queue at all.
  final Set<int> _selected = <int>{};

  /// Which chapters this title has marked read, or which episodes count as
  /// watched.
  ///
  /// Held in the page rather than read per row: the store answers from Hive,
  /// and a list that pages to a thousand rows would hit the box once per row
  /// per frame. Refreshed when the page regains focus, because the reader and
  /// the player are where most of these get set.
  final ReadChapters _readStore = ReadChapters();
  final WatchedEpisodes _watchedEpisodes = getIt<WatchedEpisodes>();
  Set<int> _read = <int>{};

  /// What is being prepared for download from this title, whether or not it was
  /// picked since the page was opened.
  BatchProgress? _batch;

  void _onBatch() {
    if (!mounted) return;
    final now = _batches.progressOf(widget.args.contentUrl);
    if (!_isManga && (now?.added ?? 0) > (_batch?.added ?? 0)) {
      unawaited(
        primeNotificationsForFirstDownload(
          context,
          titleHint: widget.args.title,
        ),
      );
    }
    setState(() => _batch = now);
  }

  /// Where the loaded window starts in the whole run.
  ///
  /// Zero while paging forward from the top, which is every ordinary series.
  /// It moves only when a range chip jumps straight to a later block, and it
  /// exists so the rows still know their real position — a download id, and
  /// the episode handed to the player, must not change meaning because
  /// somebody skipped ahead.
  int _indexOffset = 0;

  /// True while a range jump is in flight.
  bool _jumping = false;

  /// Filters the loaded window down to episodes matching a typed number.
  ///
  /// Deliberately a number and not a title: episode titles are missing on most
  /// sources, and "take me to 847" is the actual question someone asks of a
  /// thousand-episode run.
  final TextEditingController _filter = TextEditingController();
  String _query = '';

  /// A number a jump went looking for and the loaded page did not carry.
  ///
  /// Sources with gaps in their numbering exist, and the page arithmetic cannot
  /// see a gap. Remembering the miss keeps the action row from offering the
  /// same fruitless jump again, and lets the list say what happened.
  int? _jumpMiss;

  /// The row a jump landed on, tinted for a moment so the reader can see where
  /// they were put down.
  int? _flashIndex;
  Timer? _flashTimer;
  final GlobalKey _flashRowKey = GlobalKey();

  /// Identifies the episode sliver so the block strip can be told which block
  /// is actually on screen — see [_topVisiblePosition].
  final GlobalKey _listKey = GlobalKey();

  /// Caches for the two lists every build reads.
  ///
  /// [_visibleIndices] allocated a fresh `List<int>` — a thousand entries on a
  /// long run — on every build, and [_blocks] ran the whole block arithmetic
  /// twice in one build, once to decide whether to show the strip and once to
  /// fill it. Both change only when the window or the query changes, and while
  /// something is downloading the rows rebuild twice a second.
  List<int>? _visibleCache;
  List<int>? _browsedCache;
  Map<int, HistoryItem>? _historyCache;
  int? _historyIndexCache;

  /// The translation group the list is narrowed to, or null for all of them.
  /// Remembered per title: a source listing each chapter once per group is
  /// read through one group, chapter after chapter.
  String? _group;
  final TitlePrefsStore _titlePrefs = TitlePrefsStore();

  /// The groups among the loaded chapters, most chapters first.
  List<(String, int)> get _groups {
    final counts = <String, int>{};
    for (final e in _episodes) {
      final g = e.scanlator;
      if (g != null && g.isNotEmpty) counts[g] = (counts[g] ?? 0) + 1;
    }
    return counts.entries.map((e) => (e.key, e.value)).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
  }

  /// The chosen group, if it is among these chapters. A remembered one that is
  /// not narrows nothing: the list must never come up empty because of a filter
  /// nobody can see.
  String? get _activeGroup =>
      _group != null && _groups.any((g) => g.$1 == _group) ? _group : null;

  void _setGroup(String? group) {
    setState(() {
      _group = group;
      _activePage = 1;
      // A selection means the rows the viewer ticked, and narrowing the list
      // takes those rows off screen while the batch bar keeps counting them.
      _selected.clear();
      _invalidateDerived();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (widget.args.contentUrl.isNotEmpty) {
      unawaited(
        _titlePrefs.rememberScanlator(
          widget.args.provider,
          widget.args.contentUrl,
          group,
        ),
      );
    }
  }

  /// The season the list shows, for a source that lists several in one run.
  /// Null until picked: the season of the episode being watched, else the
  /// first.
  int? _season;

  /// The seasons among the loaded episodes, in order, with their counts.
  List<(int, int)> get _seasons => EpisodeSeasons.of(_episodes);

  /// The season on screen, or null when the run has only one.
  int? get _activeSeason {
    final seasons = _seasons;
    if (seasons.length < 2) return null;
    final picked = _season;
    if (picked != null && seasons.any((s) => s.$1 == picked)) return picked;
    final watching = _indexOfHistoryEpisode();
    if (watching >= 0) {
      final s = _episodes[watching].season;
      if (s != null) return s;
    }
    return seasons.first.$1;
  }

  /// How many episodes of each season are watched. Empty until the whole run
  /// is here: of part of a season it would be a wrong number.
  Map<int, int> get _watchedBySeason {
    final out = <int, int>{};
    if (!_allLoaded) return out;
    for (final e in _episodes) {
      final s = e.season;
      if (s != null && _read.contains(e.episode)) out[s] = (out[s] ?? 0) + 1;
    }
    return out;
  }

  void _setSeason(int season) {
    if (season == _activeSeason) return;
    setState(() {
      _season = season;
      _activePage = 1;
      // See _setGroup: the ticked rows are about to leave the screen.
      _selected.clear();
      _invalidateDerived();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    // One season of a long run is often shorter than the screen, and then
    // there is nothing to scroll and nothing loads the next page.
    _maybeAutoFill();
  }

  /// Puts the season holding [index] on screen, so a row being flashed or
  /// played from history is in the list to be seen.
  void _showSeasonOf(int index) {
    if (index < 0 || index >= _episodes.length) return;
    final s = _episodes[index].season;
    if (s == null || s == _activeSeason) return;
    setState(() {
      _season = s;
      _invalidateDerived();
    });
  }

  /// [_showSeasonOf] for the translation group: the row to show for the chapter
  /// at [index] is the chosen group's own copy of it. Where that group has
  /// none, the list goes back to all of them.
  int _inShownGroup(int index) {
    final group = _activeGroup;
    final chapter = _episodes[index];
    if (group == null || chapter.scanlator == group) return index;
    final number = chapterNumberOf(chapter);
    final own = number == null
        ? -1
        : _episodes.indexWhere(
            (c) => c.scanlator == group && chapterNumberOf(c) == number,
          );
    if (own >= 0) return own;
    setState(() {
      _group = null;
      _invalidateDerived();
    });
    return index;
  }

  List<EpisodeBlock>? _blocksCache;

  /// Which block the reader is looking at, as opposed to where the window
  /// starts.
  ///
  /// Scroll-loading appends without moving [_indexOffset], so at episode 480
  /// the window still started at page 1: the strip highlighted a chip left
  /// three hundred episodes ago, and [_jumpToBlock]'s same-page guard made the
  /// chip the reader was actually inside do nothing at all.
  int _activePage = 1;

  bool get _selecting => _selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _getEpisodes = getIt<GetEpisodesUseCase>();
    _episodes = List.of(widget.args.episodes);
    _page = widget.args.page;
    _totalPages = widget.args.totalPages;
    _total = widget.args.total > 0 ? widget.args.total : _episodes.length;
    _size = widget.args.size;
    _showImages = _hasAnyImage(_episodes);
    if (_isManga && widget.args.contentUrl.isNotEmpty) {
      _group = _titlePrefs.scanlatorFor(
        widget.args.provider,
        widget.args.contentUrl,
      );
    }
    _scroll.addListener(_onScroll);
    _historyService.revision.addListener(_refreshHistory);
    _batches.revision.addListener(_onBatch);
    _batch = _batches.progressOf(widget.args.contentUrl);
    _restoreSort();
    _refreshHistory();
    _refreshRead();
    _maybeAutoFill();
    unawaited(_loadCommentCounts());
    unawaited(_moveSeasonDownloads());
    if (widget.args.playEpisode != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final number = widget.args.playEpisode!;
        unawaited(
          _playLinkedEpisode(
            widget.args.playFromHistory ? _asNumberedNow(number) : number,
          ),
        );
      });
    } else if (widget.args.resumeFromHistory) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_resumeFromHistory());
      });
    } else if (widget.args.focusEpisode != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_focusOn(widget.args.focusEpisode!));
      });
    }
  }

  /// Opens the list the way round this title was left. A page of a longer run
  /// has to be asked for in that order, which would get in the way of what the
  /// page was opened to do.
  void _restoreSort() {
    final args = widget.args;
    if (_titlePrefs.sortFor(args.provider, args.contentUrl) != 'desc') return;
    if (args.offline || _allLoaded) {
      _sort = 'desc';
      _episodes = _episodes.reversed.toList();
    } else if (args.playEpisode == null &&
        args.focusEpisode == null &&
        !args.resumeFromHistory) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_toggleSort());
      });
    }
  }

  void _keepForOffline(PlaybackEntity page) {
    if (!getIt.isRegistered<OfflineTitleRepository>()) return;
    unawaited(
      getIt<OfflineTitleRepository>().noteEpisodes(
        page,
        contentUrl: widget.args.contentUrl,
      ),
    );
  }

  Future<void> _moveSeasonDownloads() async {
    if (_isManga || widget.args.offline || widget.args.contentUrl.isEmpty) {
      return;
    }
    final moves = seasonDownloadMoves(
      widget.args.contentUrl,
      _episodes,
      _downloads.byId,
    );
    if (moves.isEmpty) return;
    try {
      await _downloads.repository.relink(moves);
    } catch (e) {
      debugPrint('[episodes] downloads not moved: $e');
    }
  }

  /// Opened for a new release: puts that episode in view and marks it, from
  /// whichever block holds it.
  Future<void> _focusOn(int number) async {
    final index = _episodes.indexWhere((e) => e.episode == number);
    if (index >= 0) {
      _showSeasonOf(index);
      _flashRow(_inShownGroup(index), hold: const Duration(milliseconds: 3200));
      return;
    }
    final block = _blockToFetch(number);
    if (block != null) await _jumpToEpisode(number, block);
  }

  /// The block that has to be loaded before [number] can be in the list, or
  /// null when loading one cannot help.
  ///
  /// Null when the run is already loaded in full ([_allLoaded]): a number that
  /// is not in the list is then not in the run at all, and the chip arithmetic
  /// would happily name a block for it — sending the reader to the top of some
  /// unrelated hundred and reporting the episode missing once they got there.
  EpisodeBlock? _blockToFetch(int number) => _allLoaded
      ? null
      : blockContaining(
          number,
          total: _total,
          size: _size,
          descending: _sort == 'desc',
          firstNumber: _firstNumber,
        );

  /// Plays the episode history points at — what Continue Watching asked for.
  ///
  /// The episode can sit past the first page on a long run, so a miss in the
  /// loaded window jumps to the block holding its number first. Anything that
  /// cannot be found simply leaves the list on screen, which is where the
  /// viewer would have been anyway.
  Future<void> _resumeFromHistory() async {
    final item = _historyItem;
    if (item == null) return;
    var index = _indexOfHistoryEpisode();
    if (index < 0) {
      final number = item.episodeNumber;
      if (number == null) return;
      final block = _blockToFetch(number);
      if (block == null) return;
      if (!await _jumpToBlock(block, retry: _resumeFromHistory) || !mounted) {
        return;
      }
      index = _indexOfHistoryEpisode();
      if (index < 0) return;
    }
    await _playFrom(index);
  }

  /// Plays the episode a `/play` link named, at the link's position. A number
  /// the run does not have leaves the list on screen.
  Future<void> _playLinkedEpisode(int number) async {
    var index = _episodes.indexWhere((e) => e.episode == number);
    if (index < 0) {
      final block = _blockToFetch(number);
      if (block == null) return;
      final landed = await _jumpToBlock(
        block,
        retry: () => _playLinkedEpisode(number),
      );
      if (!landed || !mounted) return;
      index = _episodes.indexWhere((e) => e.episode == number);
      if (index < 0) return;
    }
    final ms = widget.args.startPositionMs;
    await _playFrom(
      index,
      start: ms == null ? null : Duration(milliseconds: ms),
    );
  }

  /// Continue counts the next episode from the last row's number. A row from
  /// when every season started at 1 has the wrong one: after its S3 E4 comes
  /// S3 E5, not 5.
  int _asNumberedNow(int number) {
    final item = _historyItem;
    final was = item?.episodeNumber;
    final at = _indexOfHistoryEpisode();
    if (was == null || at < 0 || _episodes[at].episode == was) return number;
    return number == (item!.nextEpisode ?? was + 1)
        ? _episodes[at].episode + 1
        : number;
  }

  int _indexOfHistoryEpisode() => _historyIndexCache ??= _findHistoryEpisode();

  /// Matched on the episode wherever history recorded a number, because the
  /// position of an episode in this list is not a property of the episode: it
  /// changes with the sort and with a jump to another block.
  ///
  /// The stored index remains the fallback for history written before the
  /// number was recorded, and there it is only trusted while the window still
  /// starts where that index was counted from.
  int _findHistoryEpisode() {
    final item = _historyItem;
    if (item == null) return -1;
    if (item.episodeNumber != null) {
      final episode = HistoryEpisodes(_episodes).of(item);
      return episode == null ? -1 : _episodes.indexOf(episode);
    }
    final index = item.episodeIndex ?? -1;
    if (index < 0 || index >= _episodes.length) return -1;
    if (_sort == 'desc') return _allLoaded ? _episodes.length - 1 - index : -1;
    return _indexOffset == 0 ? index : -1;
  }

  /// The latest history row of every loaded episode that has one.
  Map<int, HistoryItem> get _history => _historyCache ??= _computeHistory();

  Map<int, HistoryItem> _computeHistory() {
    final out = <int, HistoryItem>{};
    final url = widget.args.contentUrl;
    if (url.isEmpty) return out;
    final places = HistoryEpisodes(_episodes);
    for (final row in _historyService.getAll()) {
      if (row.contentUrl != url) continue;
      final episode = places.of(row);
      if (episode != null) out.putIfAbsent(episode.episode, () => row);
    }
    return out;
  }

  HistoryItem? _rowOf(int index) =>
      _history[_episodes[index].episode] ??
      (_isHistoryEpisode(index) ? _historyItem : null);

  /// How far the episode at [index] was left half-watched, or null when it was
  /// not begun or is over.
  HistoryItem? _unfinished(int index) {
    final row = _rowOf(index);
    return row == null || row.positionMs <= 0 || isOver(row) ? null : row;
  }

  /// Loads the next page while the list is too short to scroll.
  ///
  /// Phones as well as desktops: scroll-loading needs something to scroll, and
  /// a season filter that leaves twelve rows on a tall screen leaves none, so
  /// the run simply ended at page one with no way to ask for page two.
  void _maybeAutoFill() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (!_loadingMore &&
          _page < _totalPages &&
          _scroll.position.maxScrollExtent <= 0) {
        _loadMore();
      }
    });
  }

  void _refreshHistory() {
    final item = _historyService.get(widget.args.contentUrl);
    if (!mounted) return;
    setState(() {
      _historyItem = item;
      _invalidateDerived();
    });
    // The reader is where most marks get set, and it saves a history position
    // on the way out — so the one signal already being listened to is also the
    // moment this list is stale.
    _refreshRead();
  }

  Set<int> _loadRead() => _isManga
      ? _readStore.among(
          widget.args.provider,
          widget.args.contentUrl,
          _episodes,
        )
      : _watchedEpisodes.of(
          widget.args.provider,
          widget.args.contentUrl,
          among: _episodes,
        );

  void _refreshRead() {
    final read = _loadRead();
    if (!mounted || setEquals(read, _read)) return;
    setState(() => _read = read);
  }

  /// Whether every selected row is already read, which is what turns the one
  /// action into "mark unread".
  ///
  /// One button rather than two. Two would both be live on a mixed selection
  /// and neither would say which one the selection needed; one that flips reads
  /// the selection and names the only useful move.
  bool get _selectionAllRead =>
      _selected.isNotEmpty &&
      _selected.every((i) => _read.contains(_episodes[i].episode));

  Future<void> _toggleReadSelected() async {
    if (_selected.isEmpty) return;
    final numbers = {for (final i in _selected) _episodes[i].episode};
    await _setRead(numbers, read: !_selectionAllRead);
  }

  /// The run as marking an episode watched needs it.
  EpisodeRun get _run {
    final startLoaded = _sort == 'asc'
        ? _indexOffset == 0
        : _page >= _totalPages;
    return EpisodeRun(
      provider: widget.args.provider,
      contentUrl: widget.args.contentUrl,
      title: widget.args.title,
      thumbnail: widget.args.thumbnail,
      episodes: _episodes,
      firstNumber: startLoaded ? null : _firstNumber,
      lastNumber: _totalPages > 1 ? _firstNumber + _total - 1 : null,
    );
  }

  Future<void> _setRead(Set<int> numbers, {required bool read}) async {
    WatchedChange? change;
    if (!_isManga) {
      if (read) {
        change = await _watchedEpisodes.mark(_run, numbers);
      } else {
        await _watchedEpisodes.unmark(_run, numbers);
      }
    } else if (read) {
      await _readStore.mark(
        widget.args.provider,
        widget.args.contentUrl,
        _episodes,
        numbers,
      );
    } else {
      await _readStore.unmark(
        widget.args.provider,
        widget.args.contentUrl,
        _episodes,
        numbers,
      );
    }
    if (!mounted) return;
    setState(() {
      _read = _loadRead();
      _selected.clear();
    });
    if (change != null && change.added.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          switch ((_isManga, read)) {
            (true, true) => 'manga.marked_read_n',
            (true, false) => 'manga.marked_unread_n',
            (false, true) => 'episodes.marked_watched_n',
            (false, false) => 'episodes.marked_unwatched_n',
          }.tr(args: ['${change?.added.length ?? numbers.length}']),
        ),
        behavior: SnackBarBehavior.floating,
        persist: false,
        action: change == null
            ? null
            : SnackBarAction(
                label: 'player.undo'.tr(),
                textColor: AppColors.primary,
                onPressed: () => unawaited(_undoWatched(change!)),
              ),
      ),
    );
  }

  Future<void> _undoWatched(WatchedChange change) async {
    await _watchedEpisodes.undo(change);
    _refreshRead();
  }

  /// "Episode 5 · Pilot", for the sheets that are about one row.
  String _headingOf(EpisodeEntity episode) {
    final shown = _shownNumber(episode);
    final title = episodeRowTitle(episode, shown: shown);
    return [
      if (episode.season != null)
        episodePlaceText(episode.numberLabel)
      else if (shown != null || title.isEmpty)
        (_isManga ? 'episodes.chapter_n' : 'detail.episode_n').tr(
          args: [shown ?? '${episode.episode}'],
        ),
      if (title.isNotEmpty) title,
    ].join(' · ');
  }

  /// A long press on a row: what it is about, marking it, or starting a
  /// selection from it.
  Future<void> _showEpisodeActions(int i) async {
    final episode = _episodes[i];
    final number = episode.episode;
    final hasAbout = episode.overview?.trim().isNotEmpty ?? false;
    // 0 and below are extras no mark or tracker can hold.
    final markable = number > 0 && widget.args.contentUrl.isNotEmpty;
    // On a television the row is one stop for the remote, so what its smaller
    // buttons do is offered here.
    final download = _downloads.byId(_downloadIdOf(episode));
    final canDownload =
        isTvPlatform &&
        !(download != null &&
            (download.status.isActive || download.status.isPlayable));
    final comments = _isManga || widget.args.offline ? 0 : _commentCountFor(i);
    if (!markable && !hasAbout && !canDownload) {
      _toggleSelection(i);
      return;
    }
    final done = _read.contains(number);
    final upTo = markable ? _run.upTo(number) : const <int>{};
    final heading = _headingOf(episode);
    final place = _runPositionOf(i);
    final action = await showActionSheet<_EpisodeAction>(
      context,
      title: heading,
      actions: [
        if (hasAbout)
          SheetAction(
            value: _EpisodeAction.about,
            icon: Icons.notes_rounded,
            label: 'movie.description'.tr(),
          ),
        if (canDownload)
          SheetAction(
            value: _EpisodeAction.download,
            icon: Icons.download_outlined,
            label: 'detail.download_action'.tr(),
          ),
        if (isTvPlatform && comments > 0)
          SheetAction(
            value: _EpisodeAction.comments,
            icon: Icons.chat_bubble_outline_rounded,
            label: 'player.episode_comments'.tr(
              args: [episodePlaceText(episode.numberLabel)],
            ),
          ),
        if (markable)
          SheetAction(
            value: _EpisodeAction.toggle,
            icon: done ? Icons.remove_done_rounded : Icons.done_rounded,
            label: switch ((_isManga, done)) {
              (true, false) => 'manga.mark_read',
              (true, true) => 'manga.mark_unread',
              (false, false) => 'episodes.mark_watched',
              (false, true) => 'episodes.mark_unwatched',
            }.tr(),
          ),
        if (upTo.length > 1 && !_read.containsAll(upTo))
          SheetAction(
            value: _EpisodeAction.upTo,
            icon: Icons.done_all_rounded,
            label:
                (_isManga
                        ? 'episodes.mark_read_up_to'
                        : 'episodes.mark_watched_up_to')
                    .tr(),
          ),
        SheetAction(
          value: _EpisodeAction.select,
          icon: Icons.checklist_rounded,
          label: 'episodes.select_several'.tr(),
        ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case _EpisodeAction.about:
        await showEpisodeAbout(
          context,
          episode: episode,
          heading: heading,
          headers: widget.args.headers,
        );
      case _EpisodeAction.download:
        await (_isManga
            ? _downloadChapter(episode, place)
            : _downloadEpisode(episode));
      case _EpisodeAction.comments:
        await _openEpisodeComments(episode);
      case _EpisodeAction.toggle:
        await _setRead({number}, read: !done);
      case _EpisodeAction.upTo:
        await _setRead(upTo, read: true);
      case _EpisodeAction.select:
        // The list may have moved under the sheet; the episode has not.
        final now = _episodes.indexWhere((e) => e.episode == number);
        if (now >= 0) _toggleSelection(now);
      case null:
        break;
    }
  }

  /// A held OK while selecting: a remote gets past the end of the list, and so
  /// to the bar under it, only by scrolling through all of it.
  Future<void> _showSelectionActions() async {
    final all = _selected.length == _visibleIndices.length;
    final read = _selectionAllRead;
    final action = await showActionSheet<_SelectionAction>(
      context,
      title: 'detail.selected_n'.tr(args: ['${_selected.length}']),
      actions: [
        SheetAction(
          value: _SelectionAction.download,
          icon: Icons.download_rounded,
          label: 'detail.download_n'.tr(args: ['${_selected.length}']),
        ),
        if (widget.args.contentUrl.isNotEmpty)
          SheetAction(
            value: _SelectionAction.toggleRead,
            icon: read ? Icons.remove_done_rounded : Icons.done_all_rounded,
            label: _markSelectionKey(isManga: _isManga, read: read).tr(),
          ),
        if (!all)
          SheetAction(
            value: _SelectionAction.selectAll,
            icon: Icons.select_all_rounded,
            label: 'detail.select_all'.tr(),
          ),
        SheetAction(
          value: _SelectionAction.clear,
          icon: Icons.close_rounded,
          label: 'detail.select_none'.tr(),
        ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case _SelectionAction.download:
        await _downloadSelected();
      case _SelectionAction.toggleRead:
        await _toggleReadSelected();
      case _SelectionAction.selectAll:
        _selectAllLoaded();
      case _SelectionAction.clear:
        _clearSelection();
      case null:
        break;
    }
  }

  static bool _hasAnyImage(List<EpisodeEntity> list) {
    for (final e in list) {
      final img = e.image;
      if (img != null && img.isNotEmpty) return true;
    }
    return false;
  }

  /// Drops the derived-list caches. Every place that replaces the window or the
  /// query has to call this, or the list keeps drawing the old one.
  void _invalidateDerived() {
    _visibleCache = null;
    _browsedCache = null;
    _historyCache = null;
    _historyIndexCache = null;
    _blocksCache = null;
  }

  @override
  void dispose() {
    _historyService.revision.removeListener(_refreshHistory);
    _batches.revision.removeListener(_onBatch);
    _flashTimer?.cancel();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _filter.dispose();
    _blurProgress.dispose();
    super.dispose();
  }

  void _onScroll() {
    final next = (_scroll.offset / 80).clamp(0.0, 1.0);
    if ((next - _blurProgress.value).abs() >= 0.015) {
      _blurProgress.value = next;
    }

    _syncActivePage();

    if (!_loadingMore &&
        _query.isEmpty &&
        _page < _totalPages &&
        _scroll.position.pixels >= _scroll.position.maxScrollExtent - 600) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _page >= _totalPages) return;
    if (_resorting || _jumping || widget.args.contentUrl.isEmpty) return;
    final window = _window;
    setState(() {
      _loadingMore = true;
      _failure = null;
    });

    final result = await _getEpisodes(
      widget.args.contentUrl,
      page: _page + 1,
      size: _size,
      sort: _sort,
      provider: widget.args.provider,
    );

    if (!mounted) return;
    if (window != _window) {
      setState(() => _loadingMore = false);
      _maybeAutoFill();
      return;
    }
    switch (result) {
      case Success(:final value):
        _keepForOffline(value);
        // A run with seasons comes back whole, whichever page was asked for.
        final whole = value.page == 1;
        final merged = [if (!whole) ..._episodes, ...value.episodes];
        setState(() {
          if (whole) {
            _window++;
            _indexOffset = 0;
            _selected.clear();
          }
          _page = value.page;
          _totalPages = value.totalPages;
          _total = value.total > 0 ? value.total : _total;
          _episodes = merged;
          _loadingMore = false;
          _invalidateDerived();
        });
        _maybeAutoFill();
      case Failure(:final error):
        setState(() {
          _loadingMore = false;
          _failure = _failed(error, _loadMore, atEnd: true);
        });
    }
  }

  static ({String message, VoidCallback retry, bool atEnd}) _failed(
    Object error,
    VoidCallback retry, {
    bool atEnd = false,
  }) => (
    message: loadErrorText(error.toString().replaceFirst('Exception: ', '')),
    retry: retry,
    atEnd: atEnd,
  );

  Future<void> _toggleSort() async {
    if (_resorting || _jumping) return;
    final next = _sort == 'asc' ? 'desc' : 'asc';
    if (widget.args.offline || _allLoaded) {
      _rememberSort(next);
      setState(() {
        _window++;
        _failure = null;
        _sort = next;
        _episodes = _episodes.reversed.toList();
        _selected.clear();
        _indexOffset = 0;
        _activePage = 1;
        _invalidateDerived();
      });
      _scrollToTop();
      return;
    }
    if (widget.args.contentUrl.isEmpty) return;
    setState(() {
      _resorting = true;
      _failure = null;
    });
    final result = await _getEpisodes(
      widget.args.contentUrl,
      page: 1,
      size: _size,
      sort: next,
      provider: widget.args.provider,
    );
    if (!mounted) return;
    switch (result) {
      case Success(:final value):
        _keepForOffline(value);
        _rememberSort(next);
        final fresh = List.of(value.episodes);
        setState(() {
          _window++;
          _sort = next;
          _episodes = fresh;
          _page = value.page;
          _totalPages = value.totalPages;
          _total = value.total > 0 ? value.total : _total;
          // A selection is a set of POSITIONS, and every position in this list
          // has just come to mean a different episode. Ticking 1–10 ascending,
          // flipping the sort and pressing Download used to queue the last ten
          // episodes of the series, and the confirm dialog's bare count could
          // not show it. _jumpToBlock has cleared it for this reason all along.
          _selected.clear();
          // The window is page one again, whichever block it was before.
          _indexOffset = 0;
          _activePage = 1;
          _resorting = false;
          _invalidateDerived();
        });
        _scrollToTop();
        _maybeAutoFill();
      case Failure(:final error):
        setState(() {
          _resorting = false;
          _failure = _failed(error, _toggleSort);
        });
    }
  }

  void _rememberSort(String sort) => unawaited(
    _titlePrefs.rememberSort(
      widget.args.provider,
      widget.args.contentUrl,
      sort,
    ),
  );

  void _scrollToTop() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  /// Whether the row at [index] is the one history is pointing at.
  bool _isHistoryEpisode(int index) =>
      index >= 0 && _indexOfHistoryEpisode() == index;

  /// The number the row of [e] goes by: a chapter's own, an episode's within
  /// its season. Null for a chapter without one among others that have theirs,
  /// where its place in the list would pass for somebody else's number.
  String? _shownNumber(EpisodeEntity e) {
    if (!_isManga) return '${e.numberInSeason ?? e.episode}';
    final own = chapterNumberOf(e);
    if (own != null) return chapterNumberText(own);
    return _episodes.any((c) => chapterNumberOf(c) != null)
        ? null
        : '${e.episode}';
  }

  /// [_shownNumber] with the season said, for where no strip above says it.
  String? _placeText(EpisodeEntity e) =>
      e.season == null ? _shownNumber(e) : episodePlaceText(e.numberLabel);

  /// The rows to draw: everything loaded, or what matches what was typed.
  ///
  /// Numbers and titles both, because a source that ships episode titles makes
  /// "Marineford" a far better way to find an episode than counting to 385 —
  /// and a source that ships none loses nothing by the extra check.
  List<int> get _visibleIndices => _visibleCache ??= _computeVisible();

  /// The rows of the season and group on screen, whatever is typed.
  List<int> get _browsed => _browsedCache ??= _computeBrowsed();

  List<int> _computeBrowsed() {
    final group = _activeGroup;
    final season = _activeSeason;
    return [
      for (var i = 0; i < _episodes.length; i++)
        if ((group == null || _episodes[i].scanlator == group) &&
            (season == null || _episodes[i].season == season))
          i,
    ];
  }

  List<int> _computeVisible() {
    if (_query.isEmpty) return _browsed;
    // A typed search looks through every season: "Chapter 6" is wherever it
    // is, not only in the season on screen.
    final group = _activeGroup;
    bool inGroup(int i) => group == null || _episodes[i].scanlator == group;
    final q = _query.toLowerCase();
    // A query that is nothing but digits is an episode number, and it is
    // matched as one. As a substring "12" also listed 112, 120-129 and
    // 1200-1299 — including through labels like "Episode 112" — which buries
    // the one row that was asked for under dozens that were not. Anything
    // else is still a substring search, because that is what makes a title
    // findable.
    final number = int.tryParse(_query);
    if (number != null) {
      final shown = _rowsShowing(number).where(inGroup).toList();
      if (shown.isNotEmpty) return shown;
      return [
        for (var i = 0; i < _episodes.length; i++)
          if (inGroup(i) && _episodes[i].episode == number) i,
      ];
    }
    return [
      for (var i = 0; i < _episodes.length; i++)
        if (inGroup(i) &&
            ('${_episodes[i].episode}'.contains(q) ||
                _episodes[i].label.toLowerCase().contains(q)))
          i,
    ];
  }

  /// The rows whose own number is [number], for a run where that is not their
  /// place in it: chapters, and episodes numbered within their season. The
  /// season on screen comes first.
  Iterable<int> _rowsShowing(int number) {
    final rows = [
      for (var i = 0; i < _episodes.length; i++)
        if (_isManga
            ? chapterNumberOf(_episodes[i])?.floor() == number
            : _episodes[i].numberInSeason == number)
          i,
    ];
    final season = _activeSeason;
    return [
      for (final i in rows)
        if (_episodes[i].season == season) i,
      for (final i in rows)
        if (_episodes[i].season != season) i,
    ];
  }

  /// Jumpable blocks — 1–100, 101–200 and so on — or empty when there is
  /// nothing to jump over.
  ///
  /// A thousand-episode run is 20+ scroll-loads away from its own ending, and
  /// the only way to reach a late episode was to sit there loading pages. On a
  /// paged source the blocks line up with the pages it serves, so a jump is one
  /// request rather than every request in between.
  ///
  /// Derived from the LENGTH of the run, not from `_totalPages`. Only the
  /// server fills that field: every on-device source hands back the whole run
  /// in one answer and so reports a single page (see playback_model.dart), and
  /// keying the strip off it meant a two-thousand-episode run from CloudStream,
  /// Aniyomi or Mangayomi — the runs long enough to actually need the strip —
  /// was one flat list with no way to reach episode 1800. [episodeBlocks]
  /// already returns nothing when the run fits in a single block, which is the
  /// case the old guard was really there for.
  ///
  /// Numbers are derived from [_size] and the first episode actually loaded,
  /// not assumed to start at 1 — plenty of sources number from 0, and some
  /// carry a season's absolute numbering.
  List<EpisodeBlock> get _blocks => _blocksCache ??= _computeBlocks();

  List<EpisodeBlock> _computeBlocks() {
    if (_allLoaded) {
      return episodeBlocksOf(
        [for (final i in _browsed) _episodes[i]],
        size: _size,
        shown: (e) => _shownNumber(e) ?? '${e.episode}',
      );
    }
    return episodeBlocks(
      total: _total,
      size: _size,
      descending: _sort == 'desc',
      firstNumber: _firstNumber,
    );
  }

  /// The number the whole run starts at, recovered from whichever window is
  /// loaded. In ascending order the first loaded episode is [_indexOffset]
  /// places into the run; in descending order it is that many places from the
  /// end.
  int get _firstNumber {
    final loaded = _episodes.isEmpty ? 1 : _episodes.first.episode;
    return _sort == 'asc'
        ? loaded - _indexOffset
        : loaded - (_total - 1 - _indexOffset);
  }

  /// Whether `_episodes` already holds the entire run.
  ///
  /// True for every on-device source, which answers a whole run in one call,
  /// and true again for a server run that has been scroll-loaded to its end.
  /// It is the one thing a jump has to know: with the run in hand a block is a
  /// place to scroll to, and asking the source for it would replace the list
  /// with the same episodes — on an on-device source the page argument is
  /// ignored, so the "jump" would reload all two thousand and put the reader
  /// back at episode 1.
  bool get _allLoaded => _indexOffset == 0 && _episodes.length >= _total;

  /// Loads one block and shows it on its own, rather than appending.
  ///
  /// Replacing is the point: appending would mean fetching every page between
  /// here and there, which is the wait the blocks exist to remove.
  /// Loads [block] into the window.
  ///
  /// Returns whether the window actually changed. The caller needs to know:
  /// a failed request and "the episode is not on this page" are different
  /// answers that used to be indistinguishable, because both left `_episodes`
  /// untouched.
  ///
  /// [retry] is what the jump was made for, when it is more than the jump.
  Future<bool> _jumpToBlock(EpisodeBlock block, {VoidCallback? retry}) async {
    if (_jumping || _resorting) return false;
    // Nothing to fetch when the run is already here — see [_allLoaded]. The
    // answer means the same thing either way, so callers cannot tell a scroll
    // from a request.
    if (_allLoaded) return _scrollToBlock(block);
    if (block.page == _activePage || widget.args.contentUrl.isEmpty) {
      return false;
    }
    setState(() {
      _jumping = true;
      _failure = null;
      // A selection is a set of positions, and the positions are about to mean
      // something else.
      _selected.clear();
      // The filter searches the loaded window, and the window is being
      // replaced: a jump made with text in the field used to land on a list
      // filtered to nothing, which reads as an empty block.
      _query = '';
      _jumpMiss = null;
      _filter.clear();
      _invalidateDerived();
    });

    final result = await _getEpisodes(
      widget.args.contentUrl,
      page: block.page,
      size: _size,
      sort: _sort,
      provider: widget.args.provider,
    );
    if (!mounted) return false;
    switch (result) {
      case Success(:final value):
        _keepForOffline(value);
        setState(() {
          _window++;
          _episodes = List.of(value.episodes);
          _page = value.page;
          _totalPages = value.totalPages;
          _total = value.total > 0 ? value.total : _total;
          _indexOffset = (value.page - 1) * _size;
          _activePage = value.page;
          _jumping = false;
          _invalidateDerived();
        });
        if (_scroll.hasClients) _scroll.jumpTo(0);
        _maybeAutoFill();
        return true;
      case Failure(:final error):
        setState(() {
          _jumping = false;
          _failure = _failed(error, retry ?? () => _jumpToBlock(block));
        });
        return false;
    }
  }

  /// Moves to [block] inside the loaded run, for the sources that have no
  /// pages to ask for.
  bool _scrollToBlock(EpisodeBlock block) {
    final rows = _browsed;
    final start = block.start ?? -1;
    if (start < 0 || start >= rows.length) return false;
    setState(() {
      _activePage = block.page;
      // The same two reasons as the fetching path: a selection is a set of
      // positions the reader is about to lose sight of, and a filter would hide
      // the very row this is scrolling to.
      _selected.clear();
      _query = '';
      _jumpMiss = null;
      _filter.clear();
      _invalidateDerived();
    });
    _flashRow(rows[start]);
    return true;
  }

  /// Which block the window currently starts in.
  int get _pageOfWindow => _size < 1 ? 1 : (_indexOffset ~/ _size) + 1;

  void _setQuery(String value) {
    setState(() {
      _query = value.trim();
      _jumpMiss = null;
      // See _setGroup: the ticked rows are about to leave the screen.
      _selected.clear();
      _invalidateDerived();
    });
  }

  /// The episode history stopped on, when the run is long enough that finding
  /// it again is work. Null while a filter is typed: the rows on screen are
  /// then the ones that were asked for, not the one that was left.
  int? get _resumeNumber {
    if (_query.isNotEmpty || _episodes.length <= 12) return null;
    final at = _indexOfHistoryEpisode();
    return at < 0 ? _historyItem?.episodeNumber : _episodes[at].episode;
  }

  String _resumeText(int number) {
    final at = _indexOfHistoryEpisode();
    final episode = at < 0 ? null : _episodes[at];
    final place = episode == null
        ? _historyItem?.place
        : episode.season != null
        ? episode.numberLabel
        : _shownNumber(episode) ?? episode.label;
    if (place != null && double.tryParse(place) == null) {
      return '${'detail.continue_watching'.tr()} · ${episodePlaceText(place)}';
    }
    return (_isManga ? 'detail.continue_ch' : 'detail.continue_ep').tr(
      args: [place ?? '$number'],
    );
  }

  /// The typed filter read as an episode number, when it is one.
  int? get _queryNumber => _query.isEmpty ? null : int.tryParse(_query);

  /// The block holding the typed number, when the loaded window does not hold
  /// it — the offer behind the "go to episode 437" row.
  EpisodeBlock? get _jumpBlock {
    final number = _queryNumber;
    if (number == null || number == _jumpMiss) return null;
    if (_episodes.any((e) => e.episode == number)) return null;
    return _blockToFetch(number);
  }

  /// Loads the page holding [number] and puts that row at the top.
  Future<void> _jumpToEpisode(int number, EpisodeBlock block) async {
    final landed = await _jumpToBlock(
      block,
      retry: () => _jumpToEpisode(number, block),
    );
    if (!mounted) return;

    // The page never loaded — the request failed, or a jump was already in
    // flight. `_episodes` is untouched, and the number was known not to be in
    // the window (that was the precondition for offering the jump), so the
    // `indexWhere` below would always be -1. Reporting that as "episode 437 is
    // not on this page" is a lie about a request that never landed, and
    // setting `_jumpMiss` then suppressed the offer permanently, so there was
    // no way to retry short of retyping the query. Leave the offer standing;
    // the error banner _jumpToBlock set says what actually happened.
    if (!landed) return;

    final index = _episodes.indexWhere((e) => e.episode == number);
    if (index < 0) {
      // Genuinely absent: the page the arithmetic pointed at IS loaded and the
      // number is not on it — numbering with gaps, or a season's absolute
      // numbering. Putting the query back and saying so beats leaving the
      // reader on a block they never asked for with no explanation.
      setState(() {
        _query = '$number';
        _filter.text = '$number';
        _jumpMiss = number;
        _invalidateDerived();
      });
      return;
    }
    _flashRow(index);
  }

  /// Tints the row a jump landed on, long enough to find it and no longer.
  void _flashRow(
    int index, {
    Duration hold = const Duration(milliseconds: 1600),
  }) {
    _flashTimer?.cancel();
    setState(() => _flashIndex = index);
    _flashTimer = Timer(hold, () {
      if (mounted) setState(() => _flashIndex = null);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealRow(index));
  }

  /// Scrolls the flashed row to the top of the viewport.
  ///
  /// Two passes rather than one `Scrollable.ensureVisible`: the jump replaced
  /// the whole window, so a row forty places down has not been built and
  /// ensureVisible needs a laid-out row to measure. The first pass scrolls to a
  /// proportional estimate, which builds the rows around it; the pass that then
  /// finds the row hands the remaining pixels to ensureVisible, which is exact.
  void _revealRow(int index, {int attempt = 0}) {
    if (!mounted || !_scroll.hasClients) return;
    final rowContext = _flashRowKey.currentContext;
    if (rowContext != null) {
      Scrollable.ensureVisible(
        rowContext,
        alignment: 0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
      return;
    }
    if (attempt >= 4) return;
    final max = _scroll.position.maxScrollExtent;
    final visible = _visibleIndices;
    // The estimate is a fraction of the rows ON SCREEN, so it has to be the
    // row's position in the visible list rather than its index in the run: a
    // season or group filter makes those two different numbers, and episode
    // 1500 of a filtered list estimated from 1500 lands at the bottom whatever
    // the list is showing.
    final position = visible.indexOf(index);
    if (max <= 0 || visible.length < 2 || position < 0) return;
    _scroll.jumpTo((max * position / (visible.length - 1)).clamp(0.0, max));
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _revealRow(index, attempt: attempt + 1),
    );
  }

  /// Points the block strip at the block the top row belongs to.
  void _syncActivePage() {
    if (_blocks.length < 2) return;
    final visible = _visibleIndices;
    final position = _topVisiblePosition();
    if (position == null || position < 0 || position >= visible.length) return;
    if (_allLoaded) {
      final page = position ~/ _size + 1;
      if (_query.isEmpty && page != _activePage && mounted) {
        setState(() => _activePage = page);
      }
      return;
    }
    final block = blockContaining(
      _episodes[visible[position]].episode,
      total: _total,
      size: _size,
      descending: _sort == 'desc',
      firstNumber: _firstNumber,
    );
    final page = block?.page ?? _pageOfWindow;
    if (page != _activePage && mounted) setState(() => _activePage = page);
  }

  /// The window position of the row at the top of the viewport, or null while
  /// the list is not laid out.
  ///
  /// Walks the sliver's live children instead of dividing the scroll offset by
  /// an assumed row height: a row is one or two lines tall depending on the
  /// title its source shipped, and an estimate drifts by whole screens over a
  /// hundred of them — which is exactly the error this replaces.
  int? _topVisiblePosition() {
    final render = _listKey.currentContext?.findRenderObject();
    // No geometry means no layout has reached it yet, and asking such a sliver
    // for its constraints throws.
    if (render is! RenderSliverMultiBoxAdaptor || render.geometry == null) {
      return null;
    }
    final scrolled = render.constraints.scrollOffset;
    RenderBox? child = render.firstChild;
    while (child != null) {
      final data = child.parentData;
      if (data is! SliverMultiBoxAdaptorParentData) return null;
      final start = data.layoutOffset;
      if (start != null && start + child.size.height > scrolled) {
        // Separators share the child index space with rows: child 2n is row n.
        return ((data.index ?? 0) + 1) ~/ 2;
      }
      child = render.childAfter(child);
    }
    return null;
  }

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/main');
    }
  }

  /// What the player and the reader step through: the first episode first,
  /// whichever way the list is sorted, so that Next is the next one.
  List<int> get _inOrder => [
    for (var i = 0; i < _episodes.length; i++)
      _sort == 'desc' ? _episodes.length - 1 - i : i,
  ];

  ReaderArgs _readerArgs(List<EpisodeEntity> chapters, int at, int index) {
    final run = readingRun(chapters, at, group: _activeGroup);
    final row = _rowOf(index);
    // Continue goes back to where a chapter ended too: the next one is a swipe
    // away from there.
    final saved = _isHistoryEpisode(index) ? row : _unfinished(index);
    return ReaderArgs(
      title: widget.args.title,
      provider: widget.args.provider,
      contentUrl: widget.args.contentUrl,
      thumbnail: widget.args.thumbnail,
      chapters: run.chapters,
      initialChapterIndex: run.index,
      resumePage: row == null ? null : saved?.positionMs ?? 0,
      endsTitle: run.ends,
    );
  }

  Future<void> _playFrom(int index, {Duration? start}) async {
    if (widget.args.offline) {
      await _playOffline(index);
      return;
    }
    final order = _inOrder;
    final list = [for (final i in order) _episodes[i]];
    final at = order.indexOf(index);

    if (_isManga) {
      context.push('/reader', extra: _readerArgs(list, at, index));
      return;
    }

    final resume =
        start ?? Duration(milliseconds: _unfinished(index)?.positionMs ?? 0);
    // The engine question belongs before the player exists — see
    // confirmPlayerEngine.
    if (!await confirmPlayerEngine(context) || !mounted) return;
    context.push(
      '/player',
      extra: PlayerArgs(
        title: widget.args.title,
        year: widget.args.year,
        provider: widget.args.provider,
        headers: widget.args.headers,
        contentUrl: widget.args.contentUrl,
        thumbnail: widget.args.thumbnail,
        episodes: list,
        initialEpisodeIndex: at,
        resumePosition: resume,
        // The player used to be handed this page and nothing else, so every
        // "is there a next episode" question answered against a hundred
        // entries: opening episode 4 of a 1176-episode run meant Next went
        // grey at 100, autoplay stopped, and there was no way forward from
        // inside the player. These four say where the page sits in the run, so
        // it can fetch the next one itself.
        windowStart: _runPositionOf(order.first),
        totalEpisodes: _total,
        pageSize: _size,
        sort: 'asc',
      ),
    );
  }

  bool _isDownloaded(int index) =>
      _downloads.byId(_downloadIdOf(_episodes[index]))?.status ==
      DownloadStatus.completed;

  /// With no source to ask, the player and the reader are handed only what is
  /// on disk, so next and previous step between downloads instead of failing
  /// on the first episode that was never saved.
  Future<void> _playOffline(int index) async {
    final available = [
      for (final i in _inOrder)
        if (_isDownloaded(i)) i,
    ];
    final at = available.indexOf(index);
    if (at < 0) {
      _toast('downloads.offline_not_downloaded'.tr());
      return;
    }
    final list = [for (final i in available) _episodes[i]];

    if (_isManga) {
      context.push('/reader', extra: _readerArgs(list, at, index));
      return;
    }
    final resumeMs = _unfinished(index)?.positionMs ?? 0;
    if (!await confirmPlayerEngine(context) || !mounted) return;
    context.push(
      '/player',
      extra: PlayerArgs(
        title: widget.args.title,
        year: widget.args.year,
        provider: widget.args.provider,
        headers: const {},
        contentUrl: widget.args.contentUrl,
        thumbnail: widget.args.thumbnail,
        episodes: list,
        initialEpisodeIndex: at,
        resumePosition: Duration(milliseconds: resumeMs),
        showDownloadAction: false,
      ),
    );
  }

  /// The download id of [item], whichever kind of source this is.
  String _downloadIdOf(EpisodeEntity item) => _isManga
      ? DownloadRequest.mangaChapterId(
          contentUrl: widget.args.contentUrl,
          provider: widget.args.provider,
          chapterRef: item.mediaRef,
        )
      : DownloadRequest.videoId(
          contentUrl: widget.args.contentUrl,
          episodeNumber: item.episode,
        );

  /// Queues one video episode, asking which server and quality.
  ///
  /// The stream URL does not exist until the provider is asked for it, so this
  /// resolves first — the same call the player makes on open. That is why the
  /// button spins for a moment before the download appears: it is a real
  /// network round trip, not a delay we chose.
  Future<void> _downloadEpisode(EpisodeEntity ep) async {
    // Whether this episode is already accounted for is asked of the repository
    // at enqueue time, not here: only it can tell a genuinely finished
    // download from a row that says "downloaded" for a file that has gone.
    // Checking first meant a stale row blocked the re-download that would have
    // repaired it.
    final resolved = await _requests.resolveVideo(
      ep,
      provider: widget.args.provider,
    );
    if (!mounted) return;

    final media = resolved.media;
    if (media == null) {
      // needsPlayback: playing the episode once runs the WebView sniff, and
      // the player can then download the resolved stream.
      _toast(downloadBuildFailureMessage(resolved.failure!));
      return;
    }
    final selection = await chooseDownload(
      context,
      url: media.videoUrl,
      headers: media.headers,
      type: media.type,
      sources: media.videoSources,
    );
    if (!mounted || selection == null) return;
    final outcome = await _enqueue(
      DownloadRequestBuilder.videoRequest(
        _downloadTitle,
        ep,
        selection,
        subtitles: media.subtitles,
      ),
    );
    if (!mounted) return;
    if (outcome != EnqueueOutcome.started) {
      _toast(downloadOutcomeMessage(outcome));
      return;
    }
    unawaited(
      primeNotificationsForFirstDownload(context, titleHint: widget.args.title),
    );
  }

  void _toggleSelection(int index) {
    setState(() {
      if (!_selected.remove(index)) _selected.add(index);
    });
  }

  void _clearSelection() => setState(_selected.clear);

  /// Selects every row on screen — not every episode that is loaded, and not
  /// every episode that exists.
  ///
  /// The list pages in as you scroll, and a long-running show can have a
  /// thousand entries. "All" meaning "all 1000, including the 950 not fetched
  /// yet" would be a trap. Counting the loaded window was a trap of its own:
  /// with season 3 open it queued all 104 episodes of the run behind twelve
  /// visible checkboxes, so it is generated from the visible indices instead.
  void _selectAllLoaded() {
    final visible = _visibleIndices;
    setState(() {
      if (_selected.length == visible.length) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(visible);
      }
    });
  }

  /// Hands everything selected to [DownloadBatchQueue], in list order.
  Future<void> _downloadSelected() async {
    if (_selected.isEmpty) return;
    // The episodes, not their places: the list may be turned round or moved to
    // another block while they are being prepared.
    final picked = [
      for (final i in _selected.toList()..sort())
        (episode: _episodes[i], place: _runPositionOf(i)),
    ];
    if (picked.length >= _batchConfirmThreshold &&
        await _confirmLargeBatch([for (final p in picked) p.episode]) != true) {
      return;
    }
    if (!mounted) return;
    setState(_selected.clear);
    // Taken now: the batch may well end after this page has gone.
    final messenger = ScaffoldMessenger.of(context);
    final title = widget.args.title;
    final result = await _batches.add(_downloadTitle, picked, reader: _isManga);
    final message = downloadBatchMessage(result);
    if (message == null || !messenger.mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(mounted ? message : '$title · $message'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Batches past this size ask first. Thirty episodes is several gigabytes and
  /// a long time on mobile data; a mis-tap on "select all" should not spend it.
  static const _batchConfirmThreshold = 10;

  /// The episode numbers a batch covers, lowest to highest.
  ///
  /// The dialog used to show a bare count, and a count is the one thing that
  /// stays right when the selection is wrong. Naming the episodes puts what is
  /// about to be downloaded in front of the person confirming it.
  String _selectionRange(List<EpisodeEntity> picked) {
    var lo = picked.first;
    var hi = lo;
    for (final episode in picked) {
      if (episode.episode < lo.episode) lo = episode;
      if (episode.episode > hi.episode) hi = episode;
    }
    final from = _placeText(lo) ?? lo.label;
    final to = _placeText(hi) ?? hi.label;
    return from == to ? from : '$from–$to';
  }

  Future<bool?> _confirmLargeBatch(List<EpisodeEntity> picked) =>
      showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: Text(
            (_isManga
                    ? 'episodes.chapter_batch_title'
                    : 'detail.download_batch_title')
                .tr(),
            style: TextStyle(color: AppColors.textPrimary, fontSize: 17),
          ),
          content: Text(
            (_isManga
                    ? 'episodes.chapter_batch_body'
                    : 'detail.download_batch_body')
                .tr(
                  namedArgs: {
                    'range': _selectionRange(picked),
                    'count': '${picked.length}',
                  },
                ),
            style: TextStyle(color: AppColors.textSecondary, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                'general.cancel'.tr(),
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text('detail.download_action'.tr()),
            ),
          ],
        ),
      );

  /// Where the row at window [index] sits in the whole run, oldest first.
  ///
  /// The offline reader orders chapters by what is stored here, and storing the
  /// window position meant chapter 1 of the block starting at 301 sorted next
  /// to chapter 1 of the first block — and, in a list sorted newest-first, the
  /// last chapter sorted first.
  int _runPositionOf(int index) {
    final absolute = _indexOffset + index;
    if (_sort != 'desc' || _total <= 0) return absolute;
    return (_total - 1 - absolute).clamp(0, _total - 1);
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _downloadChapter(EpisodeEntity chapter, int place) async {
    final built = await _requests.chapter(
      _downloadTitle,
      chapter,
      chapterIndex: place,
    );
    if (!mounted) return;
    final request = built.request;
    if (request == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('detail.failed_resolve_pages'.tr())),
      );
      return;
    }
    await _enqueue(request);
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    final appBarH = topPad + 56;
    final visible = _visibleIndices;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final jumpBlock = _jumpBlock;
    final jumpNumber = _queryNumber;
    final resumeNumber = _resumeNumber;
    final failure = _failure;
    final batch = _batch;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      // Back during a selection undoes the selection. Without this the Android
      // back gesture threw away forty ticked episodes AND the page they were
      // ticked on, in one stroke, with nothing to undo it.
      child: PopScope(
        canPop: !_selecting,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _clearSelection();
        },
        child: Scaffold(
          backgroundColor: AppColors.background,
          body: Stack(
            children: [
              _episodes.isEmpty
                  ? _EmptyState(isManga: _isManga)
                  : _ListScrollbar(
                      controller: _scroll,
                      child: CustomScrollView(
                        controller: _scroll,
                        slivers: [
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(
                              16,
                              appBarH + 1,
                              16,
                              1,
                            ),
                            sliver: SliverToBoxAdapter(
                              child: Row(
                                children: [
                                  Expanded(
                                    child: _CountHeader(
                                      isManga: _isManga,
                                      loaded: _episodes.length,
                                      total: _total,
                                      // Only once the window has been moved off the
                                      // start of the run: while paging down from
                                      // the top "100 of 1176" is the truth, but
                                      // after a jump it reads as still-loading when
                                      // what it means is "these hundred, up there".
                                      rangeFrom: _indexOffset > 0
                                          ? _episodes.first.episode
                                          : null,
                                      rangeTo: _indexOffset > 0
                                          ? _episodes.last.episode
                                          : null,
                                    ),
                                  ),
                                  _SortToggle(
                                    sort: _sort,
                                    busy: _resorting,
                                    onTap: _toggleSort,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (failure != null && !failure.atEnd)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  8,
                                ),
                                child: _LoadMoreError(
                                  message: failure.message,
                                  onRetry: failure.retry,
                                ),
                              ),
                            ),
                          if (widget.args.offline)
                            SliverToBoxAdapter(
                              child: OfflineCopyBanner(
                                message:
                                    (_isManga
                                            ? 'episodes.chapter_offline_desc'
                                            : 'episodes.offline_desc')
                                        .tr(),
                                margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                              ),
                            ),
                          // Jump blocks, then the number filter. Both only appear
                          // once the run is long enough to need them — on a
                          // twelve-episode season they would be chrome over a list
                          // that already fits on two screens.
                          if (_blocks.length > 1)
                            SliverToBoxAdapter(
                              child: _BlockStrip(
                                blocks: _blocks,
                                activePage: _activePage,
                                busy: _jumping,
                                onPick: _jumpToBlock,
                              ),
                            ),
                          // Seasons, when the source lists them all in one run.
                          if (_seasons.length > 1)
                            SliverToBoxAdapter(
                              child: _SeasonStrip(
                                seasons: _seasons,
                                watched: _watchedBySeason,
                                selected: _activeSeason,
                                onPick: _setSeason,
                              ),
                            ),
                          // Translation groups, when the source lists more than
                          // one — the same chapter three times over otherwise.
                          if (_isManga && _groups.length > 1)
                            SliverToBoxAdapter(
                              child: _GroupStrip(
                                groups: _groups,
                                selected: _group,
                                onPick: _setGroup,
                              ),
                            ),
                          if (_episodes.length > 12)
                            SliverToBoxAdapter(
                              child: _EpisodeFilterField(
                                isManga: _isManga,
                                controller: _filter,
                                onChanged: _setQuery,
                              ),
                            ),
                          // Four hundred episodes in, the list opens at the top
                          // of whichever window loaded and the viewer has to
                          // flick to find their place. _focusOn already lands on
                          // an episode from whichever block holds it; until now
                          // only a deep link could ask it to.
                          if (resumeNumber != null)
                            SliverToBoxAdapter(
                              child: _ResumeJumpRow(
                                text: _resumeText(resumeNumber),
                                busy: _jumping,
                                onTap: () => unawaited(_focusOn(resumeNumber)),
                              ),
                            ),
                          // The way out of a filter that searched only the loaded
                          // window: the strip above already knows which page holds
                          // the number that was typed.
                          if (jumpBlock != null && jumpNumber != null)
                            SliverToBoxAdapter(
                              child: _JumpToEpisodeRow(
                                isManga: _isManga,
                                number: jumpNumber,
                                block: jumpBlock,
                                busy: _jumping,
                                onTap: () =>
                                    _jumpToEpisode(jumpNumber, jumpBlock),
                              ),
                            )
                          else if (_query.isNotEmpty && visible.isEmpty)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  24,
                                  16,
                                  24,
                                ),
                                child: Text(
                                  _jumpMiss != null && _jumpMiss == jumpNumber
                                      ? (_isManga
                                                ? 'episodes.chapter_jump_missing'
                                                : 'episodes.jump_missing')
                                            .tr(namedArgs: {'n': '$_jumpMiss'})
                                      : _isManga
                                      ? 'manga.no_chapter_match'.tr()
                                      : 'episodes.filter_none'.tr(
                                          namedArgs: {'query': _query},
                                        ),
                                  style: const TextStyle(
                                    color: AppColors.textHint,
                                    fontSize: 13,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ),
                          SliverList.separated(
                            key: _listKey,
                            itemCount: visible.length,
                            // Indents line up with where the row's label starts:
                            // 16 + 88 thumb + 12, or 16 + 44 number + 12.
                            separatorBuilder: (_, _) => Divider(
                              color: AppColors.divider,
                              height: 1,
                              indent: _showImages ? 116 : 72,
                            ),
                            itemBuilder: (_, position) {
                              final i = visible[position];
                              final isCurrent = _isHistoryEpisode(i);
                              final read = _read.contains(_episodes[i].episode);
                              final row = _EpisodeRow(
                                key: i == _flashIndex ? _flashRowKey : null,
                                episode: _episodes[i],
                                number: _shownNumber(_episodes[i]),
                                place:
                                    _query.isEmpty ||
                                        _episodes[i].season == null
                                    ? null
                                    : episodePlaceText(
                                        _episodes[i].numberLabel,
                                      ),
                                showImage: _showImages,
                                // The headers that unlock the stills are the ones
                                // the player was handed; a referer-locked source
                                // serves nothing without them.
                                headers: widget.args.headers,
                                isManga: _isManga,
                                flash: i == _flashIndex,
                                isCurrent: isCurrent,
                                progress: isCurrent
                                    ? _historyItem!.progress
                                    : read
                                    ? null
                                    : _unfinished(i)?.progress,
                                // In selection mode a tap picks rather than plays;
                                // opening the player from under a half-made
                                // selection is the classic multi-select mistake.
                                onTap: _selecting
                                    ? () => _toggleSelection(i)
                                    : () => _playFrom(i),
                                onLongPress: !_selecting
                                    ? () => _showEpisodeActions(i)
                                    : isTvPlatform
                                    ? _showSelectionActions
                                    : () => _toggleSelection(i),
                                selected: _selected.contains(i),
                                selecting: _selecting,
                                onDownload: _isManga
                                    ? () => _downloadChapter(
                                        _episodes[i],
                                        _runPositionOf(i),
                                      )
                                    : () => _downloadEpisode(_episodes[i]),
                                downloadId: _downloadIdOf(_episodes[i]),
                                downloads: _downloads,
                                read: read,
                                commentCount: _commentCountFor(i),
                                onComments: _isManga || widget.args.offline
                                    ? null
                                    : () => _openEpisodeComments(_episodes[i]),
                              );
                              if (!widget.args.offline || _isDownloaded(i)) {
                                return row;
                              }
                              return Opacity(opacity: 0.45, child: row);
                            },
                          ),
                          if (_loadingMore)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.symmetric(vertical: 22),
                                child: Center(
                                  child: SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      color: AppColors.primary,
                                      strokeWidth: 2.4,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (failure != null && failure.atEnd)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  12,
                                  20,
                                  0,
                                ),
                                child: _LoadMoreError(
                                  message: failure.message,
                                  onRetry: failure.retry,
                                ),
                              ),
                            ),
                          // The batch bar covers about 76px of the list while a
                          // selection is on, and it covered the last episodes'
                          // checkboxes: the run you most often want to queue is the
                          // one at the end.
                          SliverToBoxAdapter(
                            child: SizedBox(
                              height:
                                  bottomPad +
                                  (_selecting || batch != null ? 100 : 24),
                            ),
                          ),
                        ],
                      ),
                    ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ValueListenableBuilder<double>(
                  valueListenable: _blurProgress,
                  builder: (_, progress, _) => _EpisodesAppBar(
                    title: widget.args.title,
                    blurProgress: progress,
                    onBack: _goBack,
                    selectedCount: _selected.length,
                    allSelected: _selected.length == visible.length,
                    onCancelSelection: _clearSelection,
                    onSelectAll: _selectAllLoaded,
                  ),
                ),
              ),
              if (_selecting)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _BatchDownloadBar(
                    count: _selected.length,
                    onDownload: _downloadSelected,
                    onToggleRead: widget.args.contentUrl.isEmpty
                        ? null
                        : _toggleReadSelected,
                    selectionRead: _selectionAllRead,
                    isManga: _isManga,
                  ),
                )
              else if (batch != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _BatchProgressBar(
                    batch: batch,
                    onStop: () => _batches.stop(widget.args.contentUrl),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BlockStrip extends StatefulWidget {
  const _BlockStrip({
    required this.blocks,
    required this.activePage,
    required this.busy,
    required this.onPick,
  });

  final List<EpisodeBlock> blocks;
  final int activePage;
  final bool busy;
  final ValueChanged<EpisodeBlock> onPick;

  @override
  State<_BlockStrip> createState() => _BlockStripState();
}

class _BlockStripState extends State<_BlockStrip> {
  final ScrollController _strip = ScrollController();

  /// Rides on whichever chip is active, so revealing it is a measurement
  /// rather than a guess.
  final GlobalKey _activeKey = GlobalKey();

  @override
  void didUpdateWidget(covariant _BlockStrip old) {
    super.didUpdateWidget(old);
    // Follow a jump. Landing on block 14 with the strip still showing 1–4
    // leaves no indication of where you are.
    //
    // After the frame, not during it. didUpdateWidget runs BEFORE the subtree
    // rebuilds, so `_activeKey` is still mounted on the chip that was active a
    // moment ago — and `Scrollable.ensureVisible` reads its render object
    // synchronously. Called directly from here it scrolled to where the OLD
    // chip already is, i.e. did nothing, which is the exact failure the
    // measured key replaced an estimate to fix. initState already gets this
    // right a few lines down.
    if (old.activePage != widget.activePage) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealActive());
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealActive());
  }

  void _revealActive() {
    if (!mounted || !_strip.hasClients) return;
    final chip = _activeKey.currentContext;
    // The pills were assumed 108px wide, which is right for "1–100" and out by
    // half a chip for "1001–1100" — on a thousand-episode run the error
    // compounds across a dozen chips and the one you jumped to lands off
    // screen. Measured, it cannot drift.
    if (chip != null) {
      Scrollable.ensureVisible(
        chip,
        alignment: 0.5,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
      return;
    }
    // Not built: the active chip is outside the horizontal cache extent, so
    // hand the strip a rough offset and measure on the next frame.
    //
    // The jump is deferred rather than run here because this method is now
    // reachable from a post-frame callback that a scroll notification
    // scheduled — mutating a scroll position from inside that dispatch
    // re-enters the notification it came from.
    final index = widget.blocks.indexWhere((b) => b.page == widget.activePage);
    if (index < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_strip.hasClients) return;
      _strip.jumpTo(
        (index * 108.0 - 60).clamp(0.0, _strip.position.maxScrollExtent),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final built = _activeKey.currentContext;
        if (built != null) Scrollable.ensureVisible(built, alignment: 0.5);
      });
    });
  }

  @override
  void dispose() {
    _strip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 50,
      child: ListView.separated(
        controller: _strip,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsetsDirectional.only(
          start: 16,
          end: 16,
          bottom: 6,
        ),
        itemCount: widget.blocks.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final block = widget.blocks[i];
          final active = block.page == widget.activePage;
          return _BlockChip(
            key: active ? _activeKey : null,
            label: block.label,
            active: active,
            // Everything is disabled during a jump, not just the tapped one:
            // two jumps in flight would race to replace the same list.
            onTap: widget.busy ? null : () => widget.onPick(block),
          );
        },
      ),
    );
  }
}

class _BlockChip extends StatelessWidget {
  const _BlockChip({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: active,
      child: Material(
        color: active
            ? AppColors.primary
            : Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(11),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  color: active ? Colors.white : AppColors.textSecondary,
                  fontSize: 13.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  // Numerals line up between pills, so the strip does not
                  // shimmer as the digits change width under a scroll.
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Filters the loaded block down to episodes whose number contains the text.
///
/// A number pad rather than a full keyboard, and a substring rather than an
/// exact match: someone reaching for 1043 types "104" and wants to see the
/// neighbourhood, not one row.
class _EpisodeFilterField extends StatelessWidget {
  const _EpisodeFilterField({
    required this.isManga,
    required this.controller,
    required this.onChanged,
  });

  final bool isManga;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        // Not a number pad: titles are searchable too, and a keyboard that
        // cannot type "Marineford" makes half the feature unreachable.
        textInputAction: TextInputAction.search,
        style: const TextStyle(color: Colors.white, fontSize: 14),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.05),
          hintText:
              (isManga
                      ? 'episodes.chapter_filter_hint'
                      : 'episodes.filter_hint')
                  .tr(),
          hintStyle: const TextStyle(color: AppColors.textHint, fontSize: 13.5),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: 19,
            color: AppColors.textHint,
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 40),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (_, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    color: AppColors.textHint,
                    tooltip: 'general.clear'.tr(),
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                  ),
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 11),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(11),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }
}

/// The offer to load the page that actually holds a typed episode number.
///
/// The filter searches the loaded window, and the loader refuses to page in
/// more while a query is set, so typing 437 on a fresh 1176-episode list ended
/// at "no episode matching 437 in this block" with nothing to do next — while
/// the chip strip directly above it knew the answer. This is that chip, spelled
/// out and put where the answer was expected.
/// The scrollbar over the episode list.
///
/// A two-thousand row list could only be travelled by flicking, with nothing
/// saying how far into it the viewer was. The thumb is drawn even while the
/// list is still, because one that appears only mid-scroll cannot be grabbed
/// to start a scroll.
///
/// Phones only: the desktop scroll behaviour draws its own scrollbar, and a
/// second one would be painted over it.
class _ListScrollbar extends StatelessWidget {
  const _ListScrollbar({required this.controller, required this.child});

  final ScrollController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (isDesktopPlatform || isTvPlatform) return child;
    return Scrollbar(
      controller: controller,
      interactive: true,
      thumbVisibility: true,
      child: child,
    );
  }
}

/// The way back to the episode the viewer stopped on, from anywhere in the
/// run — including a block that episode is not even in.
class _ResumeJumpRow extends StatelessWidget {
  const _ResumeJumpRow({
    required this.text,
    required this.busy,
    required this.onTap,
  });

  final String text;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : onTap,
          focusColor: _kTvRowFocusFill,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                if (busy)
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primary,
                    ),
                  )
                else
                  Icon(
                    Icons.history_rounded,
                    color: AppColors.primary,
                    size: 20,
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textHint,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _JumpToEpisodeRow extends StatelessWidget {
  const _JumpToEpisodeRow({
    required this.isManga,
    required this.number,
    required this.block,
    required this.busy,
    required this.onTap,
  });

  final bool isManga;
  final int number;
  final EpisodeBlock block;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
      child: Material(
        color: AppColors.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : onTap,
          focusColor: _kTvRowFocusFill,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                if (busy)
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primary,
                    ),
                  )
                else
                  Icon(
                    Icons.my_location_rounded,
                    color: AppColors.primary,
                    size: 20,
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        (isManga
                                ? 'episodes.chapter_jump_to'
                                : 'episodes.jump_to')
                            .tr(namedArgs: {'n': '$number'}),
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'episodes.jump_loads'.tr(
                          namedArgs: {'range': block.label},
                        ),
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EpisodesAppBar extends StatelessWidget {
  const _EpisodesAppBar({
    required this.title,
    required this.blurProgress,
    required this.onBack,
    this.selectedCount = 0,
    this.allSelected = false,
    this.onCancelSelection,
    this.onSelectAll,
  });

  final String title;
  final double blurProgress;
  final VoidCallback onBack;

  final int selectedCount;
  final bool allSelected;
  final VoidCallback? onCancelSelection;
  final VoidCallback? onSelectAll;

  bool get _selecting => selectedCount > 0;

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    final progress = blurProgress.clamp(0.0, 1.0);

    // Selection is opaque regardless of scroll, and so is not glass: a
    // see-through bar over the list makes the count hard to read, and the
    // count is the only thing telling the user what is about to be
    // downloaded. Glass is a surface that shows the page; this one is
    // deliberately a surface that hides it.
    if (_selecting) {
      return Container(
        height: topPad + 56,
        decoration: BoxDecoration(
          color: AppColors.background,
          border: Border(
            bottom: BorderSide(
              color: Colors.white.withValues(alpha: 0.07),
              width: 0.5,
            ),
          ),
        ),
        padding: EdgeInsetsDirectional.fromSTEB(4, topPad + 4, 16, 0),
        child: _selectionRow(context),
      );
    }

    // The app's one bar glass: the episode list scrolls under this bar.
    return SizedBox(
      height: topPad + 56,
      child: GlassEdge(
        visibility: progress,
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(4, topPad + 4, 16, 0),
          child: _titleRow(context),
        ),
      ),
    );
  }

  Widget _selectionRow(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'general.cancel'.tr(),
        onPressed: onCancelSelection,
        icon: const Icon(Icons.close_rounded, size: 22, color: Colors.white),
      ),
      const SizedBox(width: 2),
      Expanded(
        child: Text(
          'detail.selected_n'.tr(args: ['$selectedCount']),
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            height: 1.1,
          ),
        ),
      ),
      TextButton(
        onPressed: onSelectAll,
        child: Text(
          allSelected ? 'detail.select_none'.tr() : 'detail.select_all'.tr(),
          style: TextStyle(
            color: AppColors.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );

  Widget _titleRow(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'general.back'.tr(),
        onPressed: onBack,
        icon: const Icon(
          Icons.arrow_back_ios_new_rounded,
          size: 20,
          color: Colors.white,
        ),
      ),
      const SizedBox(width: 2),
      Expanded(
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            height: lineHeightFor(context, 1.1),
          ),
        ),
      ),
    ],
  );
}

class _SortToggle extends StatelessWidget {
  const _SortToggle({
    required this.sort,
    required this.busy,
    required this.onTap,
  });
  final String sort;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDesc = sort == 'desc';
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: busy ? null : onTap,
        borderRadius: BorderRadius.circular(22),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Ink(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (busy)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.textSecondary,
                      ),
                    )
                  else
                    Icon(
                      isDesc
                          ? Icons.arrow_downward_rounded
                          : Icons.arrow_upward_rounded,
                      color: AppColors.textPrimary,
                      size: 16,
                    ),
                  const SizedBox(width: 6),
                  Text(
                    isDesc
                        ? 'search.sort_newest'.tr()
                        : 'search.sort_oldest'.tr(),
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CountHeader extends StatelessWidget {
  const _CountHeader({
    required this.isManga,
    required this.loaded,
    required this.total,
    this.rangeFrom,
    this.rangeTo,
  });
  final bool isManga;
  final int loaded;
  final int total;

  /// The episode numbers the loaded window actually covers, set only once the
  /// window has been moved off the start of the run.
  final int? rangeFrom;
  final int? rangeTo;

  @override
  Widget build(BuildContext context) {
    final from = rangeFrom;
    final to = rangeTo;
    final showOf = total > 0 && total > loaded;
    final label = from != null && to != null
        ? (isManga ? 'episodes.chapter_range_of' : 'episodes.range_of').tr(
            namedArgs: {'from': '$from', 'to': '$to', 'total': '$total'},
          )
        : showOf
        ? (isManga ? 'episodes.chapter_count_of' : 'detail.episodes_count_of')
              .tr(args: ['$loaded', '$total'])
        : (isManga ? 'episodes.chapter_count' : 'detail.episodes_count').tr(
            args: ['$total'],
          );
    return Text(
      label,
      style: const TextStyle(
        color: AppColors.textSecondary,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
    );
  }
}

class _LoadMoreError extends StatelessWidget {
  const _LoadMoreError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border, width: 0.6),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: AppColors.textHint,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
          ),
          TextButton(onPressed: onRetry, child: Text('general.retry'.tr())),
        ],
      ),
    );
  }
}

/// The number as the column shows it.
///
/// Zero-padded to two so single digits line up under double ones, and left
/// alone past that — padding "1043" would do nothing except make the string
/// longer.
String _episodeNumberLabel(String? number) => number?.padLeft(2, '0') ?? '–';

/// Matches a label that says nothing the number column does not.
///
/// Sources routinely name every entry "Episode 12" / "12-qism" / "Серия 12",
/// so the row read "12  Episode 12" — the same fact twice, in a list where
/// vertical space is the scarce thing. Anchored at both ends and required to
/// contain the episode's own number, so "Episode 12: Marineford" keeps its
/// title.
final RegExp _redundantEpisodeLabel = RegExp(
  // Two orders, because languages differ on which comes first:
  //   "Episode 12", "Серия 12", "حلقة 12"   — word then number
  //   "12-qism", "12-bo'lim", "12 серия"     — number then word
  r'^\s*(?:'
  r'(?:episode|episodio|ep|серия|серія|qism|bo[ʻ’\x27]?lim|فصل|حلقة)'
  r'\s*[.:\-]?\s*0*(\d+)'
  r'|'
  r'0*(\d+)\s*[.:\-]?\s*'
  r'(?:episode|episodio|ep|серия|серія|qism|bo[ʻ’\x27]?lim|فصل|حلقة)'
  r')\s*$',
  caseSensitive: false,
);

/// What the title line should say, or an empty string when the number column
/// has already said it.
///
/// Public only so a test can run the real thing. The rule had a test that
/// re-declared the regex and read the two capture groups correctly, while this
/// function read only the first and crashed on every label of the other shape
/// — a test of the rule cannot catch the implementation drifting from it.
///
/// [shown] is what the number column says, when that is not the episode's
/// number: a chapter goes by its own.
String episodeRowTitle(EpisodeEntity episode, {String? shown}) {
  final label = episode.label.trim();
  if (label.isEmpty) return '';
  final match = _redundantEpisodeLabel.firstMatch(label);
  if (match == null) return label;
  // The pattern has two alternatives and therefore two groups: the number is
  // in the first when the word comes first ("Episode 12") and in the second
  // when it does not ("12-qism", "1 серия"). Only one of them can be set, so
  // reading group 1 with a `!` threw on every label of the second shape — and
  // it threw during build, which took the whole episode list down rather than
  // one row's title.
  final number = match.group(1) ?? match.group(2);
  final said = shown ?? '${episode.numberInSeason ?? episode.episode}';
  return number != null && int.tryParse(number) == int.tryParse(said)
      ? ''
      : label;
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    super.key,
    required this.episode,
    required this.number,
    this.place,
    required this.showImage,
    required this.onTap,
    required this.headers,
    required this.downloadId,
    required this.downloads,
    this.isManga = false,
    this.onLongPress,
    this.selected = false,
    this.selecting = false,
    this.flash = false,
    this.isCurrent = false,
    this.progress,
    this.onDownload,
    this.read = false,
    this.commentCount = 0,
    this.onComments,
  });

  final EpisodeEntity episode;

  /// What the row goes by, or null for a chapter with no number.
  final String? number;

  /// "S2 E3" in place of [number], among rows of more than one season.
  final String? place;
  final bool showImage;
  final VoidCallback onTap;

  /// Whatever the page was handed for this source, forwarded to the thumbnail.
  final Map<String, String> headers;

  final String downloadId;
  final GetDownloadsUseCase downloads;

  /// A reading source rather than a video one. Decides the trailing icon, which
  /// used to key off "does this row have a download button" — true only for
  /// manga back when only manga could be downloaded, and wrong the moment
  /// episodes became downloadable too.
  final bool isManga;

  final VoidCallback? onLongPress;
  final bool selected;

  /// Whether the list as a whole is in multi-select. The row needs this, not
  /// just [selected]: every row shows a checkbox once selection starts, so the
  /// user can see what is tappable.
  final bool selecting;

  /// Briefly tinted because a jump just put the reader on this row. A hundred
  /// rows all look alike, and "you are here" has to be visible for a moment or
  /// the jump lands nowhere in particular.
  final bool flash;

  /// The one Continue points at.
  final bool isCurrent;

  /// How far a half-watched episode got, and the current one whatever its
  /// state.
  final double? progress;
  final VoidCallback? onDownload;

  /// Already read or watched, so the row steps back.
  ///
  /// Dimmed rather than struck through or hidden: a list of four hundred
  /// chapters is scanned, not read, and the thing being looked for is the
  /// boundary between what is done and what is not. Dimming makes that boundary
  /// a single visible edge; a tick on every finished row makes four hundred
  /// ticks. The row stays fully tappable — re-reading is normal.
  ///
  /// Named for the reading source it started on, and kept that way because a
  /// source-reading gate in chapter_read_state_test spells it out; the page
  /// decides which store answers it, and for a video source that store is
  /// history.
  final bool read;

  /// Shown as a small chip when there is at least one; a tap opens the thread.
  final int commentCount;
  final VoidCallback? onComments;

  @override
  Widget build(BuildContext context) {
    final hasSub = episode.hasSub == true;
    final hasDub = episode.hasDub == true;
    final shown = place ?? _episodeNumberLabel(number);
    var label = episodeRowTitle(episode, shown: number);
    // No number column beside a picture, so nothing would name the row.
    if (label.isEmpty && showImage) {
      label =
          place ??
          (isManga ? 'episodes.chapter_n' : 'detail.episode_n').tr(
            args: [number ?? shown],
          );
    }
    final meta = _meta(context, episode);
    final hasComments = commentCount > 0 && onComments != null;
    // Said with a tick as well as by dimming: an episode that was not
    // downloaded is dimmed the same way in the offline list.
    final watched = read && progress == null && !isManga;

    return _RowTap(
      onTap: onTap,
      onLongPress: onLongPress,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        color: selected
            ? AppColors.primary.withValues(alpha: 0.10)
            : flash
            ? AppColors.primary.withValues(alpha: 0.18)
            : Colors.transparent,
        padding: EdgeInsets.symmetric(
          horizontal: 16,
          vertical: showImage ? 8 : 14,
        ),
        child: Opacity(
          // The current chapter or episode keeps its full weight even once it
          // is finished: "where I am" outranks "what I have done" on a list
          // somebody has just opened to carry on.
          opacity: read && progress == null ? 0.45 : 1,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (showImage) ...[
                    _EpisodeThumb(
                      image: episode.image,
                      number: shown,
                      headers: headers,
                    ),
                    const SizedBox(width: 12),
                  ] else
                    // A minimum, not a fixed width, and a size that steps down
                    // past three digits.
                    //
                    // A hard 44pt box at 22pt w900 fits three characters. On the
                    // shows this screen exists for — a thousand-episode run — the
                    // fourth digit ran straight into the title beside it.
                    // Tabular figures so the column of numbers stays a column
                    // rather than jittering with the glyph widths.
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 44),
                      child: Text(
                        shown,
                        maxLines: 1,
                        style: TextStyle(
                          color: isCurrent
                              ? AppColors.primary
                              : AppColors.textHint,
                          fontSize: shown.length > 3 ? 16 : 22,
                          fontWeight: FontWeight.w900,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  if (!showImage) const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Absent, not empty, when the label said nothing the
                        // number column has not: an empty Text still claims a
                        // line box, so the row would keep the height of a title
                        // it is not showing.
                        if (label.isNotEmpty)
                          Text(
                            label,
                            maxLines: showImage ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: showImage
                                  ? AppColors.textPrimary
                                  : AppColors.textSecondary,
                              fontSize: showImage ? 13 : 14,
                              fontWeight: showImage
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              height: 1.25,
                            ),
                          ),
                        if (meta.isNotEmpty) ...[
                          if (label.isNotEmpty) const SizedBox(height: 2),
                          Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textHint,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                        if (hasSub || hasDub || hasComments) ...[
                          if (hasSub || hasDub) const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (hasSub)
                                const _LangChip(label: 'SUB', primary: true),
                              if (hasDub)
                                const _LangChip(label: 'DUB', primary: false),
                              if (hasComments)
                                _CommentCountChip(
                                  count: commentCount,
                                  episode: episodePlaceText(
                                    episode.numberLabel,
                                  ),
                                  // While selecting, the whole row picks.
                                  onTap: selecting ? null : onComments,
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (selecting) ...[
                    // What is already on disk is exactly the information needed
                    // to choose, and selection used to hide it behind the
                    // checkbox — so a batch happily re-queued ten episodes the
                    // reader already had.
                    _DownloadedTick(id: downloadId, downloads: downloads),
                    Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.circle_outlined,
                      size: 24,
                      color: selected ? AppColors.primary : AppColors.textHint,
                    ),
                  ] else ...[
                    if (onDownload != null) ...[
                      _DownloadControl(
                        id: downloadId,
                        downloads: downloads,
                        onDownload: onDownload!,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: isCurrent
                            ? AppColors.primary.withValues(alpha: 0.15)
                            : AppColors.surfaceVariant,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isManga
                            ? Icons.menu_book_outlined
                            : watched
                            ? Icons.check_rounded
                            : Icons.play_arrow_rounded,
                        semanticLabel: watched ? 'detail.watched'.tr() : null,
                        color: isCurrent
                            ? AppColors.primary
                            : AppColors.textPrimary,
                        size: 18,
                      ),
                    ),
                  ],
                ],
              ),
              if (progress != null)
                Padding(
                  padding: EdgeInsetsDirectional.only(
                    start: showImage ? 0 : 56,
                    top: 6,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(1.5),
                    child: LinearProgressIndicator(
                      value: progress!,
                      minHeight: 3,
                      backgroundColor: AppColors.divider,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        AppColors.primary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _meta(BuildContext context, EpisodeEntity e) {
    final parts = <String>[];
    final air = e.airdate;
    final run = e.runtime;
    final group = e.scanlator;
    if (isManga && group != null && group.isNotEmpty) parts.add(group);
    if (air != null && air.isNotEmpty) {
      final day = DateTime.tryParse(air);
      parts.add(
        day == null
            ? air
            : AppDates.format(
                day,
                locale: Localizations.localeOf(context).toString(),
                pattern: AppDates.pattern,
              ),
      );
    }
    if (run != null && run.isNotEmpty) parts.add(run);
    return parts.join(' · ');
  }
}

/// The tap and the long press of a whole row.
///
/// A remote has no long press an InkWell would hear, only a held OK. The row is
/// one stop there: its buttons lie inside it, where an arrow key does not lead.
class _RowTap extends StatefulWidget {
  const _RowTap({required this.onTap, this.onLongPress, required this.child});

  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  State<_RowTap> createState() => _RowTapState();
}

class _RowTapState extends State<_RowTap> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    if (!isTvPlatform) {
      return InkWell(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onSecondaryTap: widget.onLongPress,
        child: widget.child,
      );
    }
    return TvFocusable(
      onPressed: widget.onTap,
      onLongPressed: widget.onLongPress,
      borderRadius: 0,
      scale: 1,
      ringColor: Colors.transparent,
      ensureVisibleAlignment: 0.3,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: ColoredBox(
        color: _focused ? _kTvRowFocusFill! : Colors.transparent,
        child: widget.child,
      ),
    );
  }
}

class _CommentCountChip extends StatelessWidget {
  const _CommentCountChip({
    required this.count,
    required this.episode,
    required this.onTap,
  });

  final int count;
  final String episode;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final box = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        heightFactor: 1,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.chat_bubble_outline_rounded,
              size: 13,
              color: AppColors.textHint,
            ),
            const SizedBox(width: 3),
            Text(
              count > 999 ? '999+' : '$count',
              style: const TextStyle(
                color: AppColors.textHint,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
    return Semantics(
      button: onTap != null,
      label: 'player.episode_comments'.tr(args: [episode]),
      child: onTap == null
          ? box
          : InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(22),
              child: box,
            ),
    );
  }
}

/// Names the one action that marks a selection, or takes the marks back.
String _markSelectionKey({required bool isManga, required bool read}) =>
    switch ((isManga, read)) {
      (true, true) => 'manga.mark_unread',
      (true, false) => 'manga.mark_read',
      (false, true) => 'episodes.unwatched',
      (false, false) => 'detail.watched',
    };

/// The bottom action bar shown while episodes are selected.
///
/// Bottom rather than in the app bar: on a tall phone the primary action of a
/// selection is the one thing that must stay under the thumb, and the app bar
/// is already carrying the count and "select all".
class _BatchDownloadBar extends StatelessWidget {
  const _BatchDownloadBar({
    required this.count,
    required this.onDownload,
    this.onToggleRead,
    this.selectionRead = false,
    this.isManga = false,
  });

  final int count;
  final VoidCallback onDownload;

  /// Marks the selection read or watched, or takes that back.
  final VoidCallback? onToggleRead;
  final bool isManga;

  /// Whether everything selected is already read, which is what names the
  /// action. See [_EpisodesPageState._selectionAllRead].
  final bool selectionRead;

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad + 12),
      decoration: BoxDecoration(
        color: AppColors.navBackground,
        border: Border(top: BorderSide(color: AppColors.divider, width: 0.5)),
      ),
      child: SizedBox(
        height: 46,
        width: double.infinity,
        child: Row(
          children: [
            // Second, and outlined. Downloading is what this bar was built for
            // and what a long selection is usually for; marking read is the
            // cheaper, more reversible act and takes the quieter half.
            Expanded(
              child: FilledButton.icon(
                onPressed: onDownload,
                icon: const Icon(Icons.download_rounded, size: 19),
                label: Text(
                  'detail.download_n'.tr(args: ['$count']),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (onToggleRead != null) ...[
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onToggleRead,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textPrimary,
                    side: BorderSide(color: AppColors.divider),
                  ),
                  icon: Icon(
                    selectionRead
                        ? Icons.remove_done_rounded
                        : Icons.done_all_rounded,
                    size: 19,
                  ),
                  label: Text(
                    _markSelectionKey(
                      isManga: isManga,
                      read: selectionRead,
                    ).tr(),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// How far the picked episodes have got into the downloads.
class _BatchProgressBar extends StatelessWidget {
  const _BatchProgressBar({required this.batch, required this.onStop});

  final BatchProgress batch;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return Container(
      padding: EdgeInsetsDirectional.fromSTEB(16, 12, 8, bottomPad + 12),
      decoration: BoxDecoration(
        color: AppColors.navBackground,
        border: Border(top: BorderSide(color: AppColors.divider, width: 0.5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'detail.download_queueing_n'.tr(
                    namedArgs: {
                      'n': '${batch.done}',
                      'total': '${batch.total}',
                    },
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(1.5),
                  child: LinearProgressIndicator(
                    value: batch.done / batch.total,
                    minHeight: 3,
                    backgroundColor: AppColors.divider,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: onStop,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.textSecondary,
              minimumSize: const Size(44, 46),
            ),
            child: Text('general.cancel'.tr()),
          ),
        ],
      ),
    );
  }
}

/// The download affordance for one row, and the only thing on the page that
/// watches the download service.
///
/// The page State used to hold that listener and answer it with a bare
/// `setState` on itself. [GetDownloadsUseCase.revision] ticks twice a second while
/// anything is downloading, so twice a second the ENTIRE row subtree rebuilt —
/// thumbnail, title, meta line, progress ring, focus decoration — for every row
/// on screen, whether or not anything about it had changed. On a TV box that is
/// the frame budget spent on rows that did not move.
///
/// Listening here narrows the rebuild to this widget. The per-row
/// `downloads.byId(id)` is cheap now: the local data source keeps each row
/// decoded until it is rewritten, so a tick reads a map rather than parsing
/// JSON once per row.
class _DownloadControl extends StatelessWidget {
  const _DownloadControl({
    required this.id,
    required this.downloads,
    required this.onDownload,
  });

  final String id;
  final GetDownloadsUseCase downloads;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: downloads.revision,
    builder: (context, _, _) => _control(downloads.byId(id)),
  );

  /// A fixed 48dp slot whatever the state. The states swap under a scrolling
  /// list, and a control that changes width takes the play button next to it
  /// along for the ride.
  Widget _slot(Widget child) =>
      SizedBox(width: 48, height: 48, child: Center(child: child));

  Widget _control(DownloadItem? download) {
    final status = download?.status;

    if (status == DownloadStatus.downloading ||
        status == DownloadStatus.pending) {
      return Semantics(
        label: 'detail.download_in_progress'.tr(),
        child: _slot(
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              value: status == DownloadStatus.downloading
                  ? download?.progress
                  : null,
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
        ),
      );
    }

    if (status == DownloadStatus.completed) {
      return Semantics(
        label: 'downloads.downloaded'.tr(),
        child: _slot(
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.surfaceVariant,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.download_done_rounded,
              color: AppColors.success,
              size: 18,
            ),
          ),
        ),
      );
    }

    final failed = status == DownloadStatus.failed;
    final button = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant,
        shape: BoxShape.circle,
      ),
      child: Icon(
        failed ? Icons.refresh_rounded : Icons.download_outlined,
        // The retry glyph IS the failure signal on this row — it has to stay
        // red rather than turn into whatever the accent is.
        color: failed ? AppColors.error : AppColors.textSecondary,
        size: 18,
      ),
    );
    final label = failed ? 'general.retry'.tr() : 'detail.download_action'.tr();

    // Shows the state there; a remote starts it from the row's menu.
    if (isTvPlatform) {
      return Semantics(
        button: true,
        label: label,
        child: TvFocusable(
          onPressed: onDownload,
          borderRadius: 20,
          child: _slot(button),
        ),
      );
    }

    // Off TV it was a bare 34px GestureDetector: under the 48dp minimum, eight
    // pixels from the play button, with no ripple to say it had been hit and
    // nothing for a screen reader to announce. A mis-tap here starts a download
    // instead of playback, or the other way round.
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        child: SizedBox(
          width: 48,
          height: 48,
          child: InkResponse(
            onTap: onDownload,
            radius: 24,
            child: Center(child: button),
          ),
        ),
      ),
    );
  }
}

/// "Already on disk", shown beside the checkbox during selection.
class _DownloadedTick extends StatelessWidget {
  const _DownloadedTick({required this.id, required this.downloads});

  final String id;
  final GetDownloadsUseCase downloads;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: downloads.revision,
    builder: (context, _, _) {
      if (downloads.byId(id)?.status != DownloadStatus.completed) {
        return const SizedBox.shrink();
      }
      return Semantics(
        label: 'downloads.downloaded'.tr(),
        child: const Padding(
          padding: EdgeInsetsDirectional.only(end: 10),
          child: Icon(
            Icons.download_done_rounded,
            color: AppColors.success,
            size: 18,
          ),
        ),
      );
    },
  );
}

class _EpisodeThumb extends StatelessWidget {
  const _EpisodeThumb({
    required this.image,
    required this.number,
    required this.headers,
  });
  final String? image;
  final String number;
  final Map<String, String> headers;

  /// The slot these are drawn into, and what they are decoded at.
  static const double _width = 88;
  static const double _height = 50;

  @override
  Widget build(BuildContext context) {
    final url = image;
    // Decoded at the size it is drawn at. A 1280×720 still in an 88px slot
    // holds two hundred times the pixels it can show, and a long list holds
    // dozens of them at once.
    final decodeWidth = (_width * MediaQuery.devicePixelRatioOf(context))
        .round();

    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: _width,
        height: _height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // CachedNetworkImage, not Image.network — the rest of the app made
            // this move already. Image.network caches in memory only, so
            // scrolling back up a season re-downloaded every still; it was
            // never given the source's headers, so referer-locked hosts
            // answered with nothing and the list drew a screen of grey film
            // strips; and its loadingBuilder swapped the fallback in on every
            // chunk, so each thumbnail flickered where it should have faded.
            if (url != null && url.isNotEmpty)
              CachedNetworkImage(
                imageUrl: url,
                httpHeaders: headers.isEmpty ? null : headers,
                fit: BoxFit.cover,
                memCacheWidth: decodeWidth > 0 ? decodeWidth : null,
                fadeInDuration: const Duration(milliseconds: 240),
                placeholder: (_, _) => const _ThumbFallback(),
                errorWidget: (_, _, _) => const _ThumbFallback(),
              )
            else
              const _ThumbFallback(),
            Positioned(
              left: 4,
              bottom: 3,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  number,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThumbFallback extends StatelessWidget {
  const _ThumbFallback();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.surfaceVariant,
      alignment: Alignment.center,
      child: const Icon(
        Icons.movie_outlined,
        color: AppColors.textHint,
        size: 18,
      ),
    );
  }
}

class _LangChip extends StatelessWidget {
  const _LangChip({required this.label, required this.primary});
  final String label;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final color = primary ? AppColors.primary : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.4), width: 0.8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.isManga});

  final bool isManga;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.video_library_outlined,
            color: AppColors.textHint,
            size: 48,
          ),
          const SizedBox(height: 12),
          Text(
            (isManga ? 'episodes.no_chapters' : 'detail.no_episodes').tr(),
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}

/// One chip per translation group, with how many chapters it has here.
class _GroupStrip extends StatelessWidget {
  const _GroupStrip({
    required this.groups,
    required this.selected,
    required this.onPick,
  });

  final List<(String, int)> groups;
  final String? selected;
  final ValueChanged<String?> onPick;

  @override
  Widget build(BuildContext context) {
    final active = groups.any((g) => g.$1 == selected) ? selected : null;
    Widget chip(String label, bool on, VoidCallback tap) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        selected: on,
        showCheckmark: false,
        onSelected: (_) => tap(),
        selectedColor: AppColors.primary.withValues(alpha: 0.22),
        backgroundColor: AppColors.surface,
        side: BorderSide(
          color: on ? AppColors.primary : AppColors.border,
          width: 0.8,
        ),
        labelStyle: TextStyle(
          color: on ? AppColors.textPrimary : AppColors.textSecondary,
          fontWeight: FontWeight.w700,
          fontSize: 12.5,
        ),
      ),
    );
    return SizedBox(
      height: 54,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
        children: [
          chip('episodes.all_groups'.tr(), active == null, () => onPick(null)),
          for (final (name, count) in groups)
            chip('$name · $count', active == name, () => onPick(name)),
        ],
      ),
    );
  }
}

/// One chip per season, for a source that lists every season in one run.
class _SeasonStrip extends StatefulWidget {
  const _SeasonStrip({
    required this.seasons,
    required this.watched,
    required this.selected,
    required this.onPick,
  });

  final List<(int, int)> seasons;

  /// How many of each are watched, for the ones begun.
  final Map<int, int> watched;
  final int? selected;
  final ValueChanged<int> onPick;

  @override
  State<_SeasonStrip> createState() => _SeasonStripState();
}

class _SeasonStripState extends State<_SeasonStrip> {
  final ScrollController _strip = ScrollController();

  /// Rides on whichever chip is selected, so revealing it is a measurement
  /// rather than a guess at chip widths.
  final GlobalKey _activeKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealActive());
  }

  @override
  void didUpdateWidget(covariant _SeasonStrip old) {
    super.didUpdateWidget(old);
    // The strip never followed the selection: picking season 12 left it
    // showing season 1, so the list below belonged to a season the viewer
    // could not see was chosen.
    //
    // After the frame, because didUpdateWidget runs before the subtree
    // rebuilds and `_activeKey` is still on the chip that was selected a
    // moment ago — see _BlockStripState, which hit exactly this.
    if (old.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealActive());
    }
  }

  void _revealActive() {
    if (!mounted || !_strip.hasClients) return;
    final chip = _activeKey.currentContext;
    if (chip != null) {
      Scrollable.ensureVisible(
        chip,
        alignment: 0.5,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void dispose() {
    _strip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return SizedBox(
      height: 54,
      child: ListView(
        controller: _strip,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
        children: [
          for (final (season, count) in widget.seasons)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ChoiceChip(
                key: season == selected ? _activeKey : null,
                label: Text(
                  '${season == 0 ? 'episodes.specials'.tr() : 'episodes.season_n'.tr(args: ['$season'])} · '
                  '${widget.watched.containsKey(season) ? '${widget.watched[season]} / ' : ''}$count',
                  maxLines: 1,
                ),
                selected: season == selected,
                showCheckmark: false,
                onSelected: (_) => widget.onPick(season),
                selectedColor: AppColors.primary.withValues(alpha: 0.22),
                backgroundColor: AppColors.surface,
                side: BorderSide(
                  color: season == selected
                      ? AppColors.primary
                      : AppColors.border,
                  width: 0.8,
                ),
                labelStyle: TextStyle(
                  color: season == selected
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
