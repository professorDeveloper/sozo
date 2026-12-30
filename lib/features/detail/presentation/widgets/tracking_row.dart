import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/extractor/provider_manager.dart';
import 'package:soplay/core/content/catalogue.dart';
import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/anilist/data/anilist_api.dart';
import 'package:soplay/features/anilist/data/anilist_link_store.dart';
import 'package:soplay/features/anilist/data/anilist_service.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/anilist/presentation/widgets/anilist_brand.dart';
import 'package:soplay/features/anilist/presentation/widgets/anilist_link_sheet.dart';
import 'package:soplay/features/anilist/presentation/widgets/anilist_logo.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_row.dart';
import 'package:soplay/features/detail/presentation/widgets/tracking_sheet.dart';
import 'package:soplay/features/mal/data/mal_link_store.dart';
import 'package:soplay/features/mal/data/mal_service.dart';
import 'package:soplay/features/mal/domain/entities/mal_entities.dart';
import 'package:soplay/features/mal/presentation/widgets/mal_brand.dart';
import 'package:soplay/features/mal/presentation/widgets/mal_link_sheet.dart';
import 'package:soplay/features/trakt/data/trakt_api.dart';
import 'package:soplay/features/trakt/data/trakt_hub_models.dart';
import 'package:soplay/features/trakt/data/trakt_service.dart';
import 'package:soplay/features/trakt/data/trakt_tracker.dart';
import 'package:soplay/features/trakt/presentation/trakt_brand.dart';
import 'package:soplay/features/trakt/presentation/trakt_hub_controller.dart';
import 'package:soplay/features/trakt/presentation/trakt_hub_widgets.dart';
import 'package:soplay/features/trakt/presentation/trakt_link_sheet.dart';

/// Where you are on this title, on the tracker you use — and the two buttons
/// that move it.
///
/// "Track on AniList" and "Track on MyAnimeList" were two rows in the overflow
/// menu that opened a sheet each. Neither said whether the title was tracked,
/// let alone how far along it was; that lived on the tracker's site. This is
/// one row per connected tracker, on the page, with the real number on it —
/// "Watching 5/12" — and − + to move it without leaving.
///
/// Shown only for a tracker that is connected. A title the tracker does not
/// know yet (no link) offers to link it, through the same sheet as before.
///
/// Only on a page built from AniList's catalogue. That is where the ids the
/// trackers key on are certain, and where the viewer is browsing the wide
/// view a list belongs to; a provider page or a TMDB series has neither, and
/// "Track on AniList" under one was a row that could only ever fail.
///
/// MyAnimeList only for anime: the MAL client here writes to the anime list,
/// and a manga's chapters sent there would land on nothing.
class TrackingRow extends StatefulWidget {
  const TrackingRow({super.key, required this.detail});

  final DetailEntity detail;

  /// Whether AniList could know this title.
  ///
  /// It used to require an AniList id on the record, which only a catalogue
  /// title carries — so every title opened from an anime source, Sozo's own
  /// or CloudStream's, had no tracking row at all, though the row already
  /// knew how to link a title by hand. Now any anime, manga or novel source
  /// gets it; one without an id offers to link it.
  static bool applies(DetailEntity detail) {
    if (detail.record?.anilistId != null) return true;
    final id = detail.provider;
    // A catalogue page without an AniList id is TMDB's: films and series.
    if (Catalogue.isId(id)) return false;
    if (id.contentMode != ContentMode.video) return true; // manga, novels
    if (id.startsWith('an:')) return true; // Aniyomi is anime
    try {
      final p = getIt<ProviderManager>().getProvider(id);
      return (p?.category ?? '').toLowerCase() == 'anime';
    } catch (_) {
      return false;
    }
  }

  /// Manga or a novel, whether the record says so or the source does.
  static bool isManga(DetailEntity detail) =>
      detail.record?.isManga ??
      detail.provider.contentMode != ContentMode.video;

  static bool malApplies(DetailEntity detail) =>
      applies(detail) && !isManga(detail);

  /// Trakt is films and series: any video title, a TMDB catalogue page and
  /// a source's page alike — not manga or novels.
  static bool traktApplies(DetailEntity detail) {
    if (isManga(detail)) return false;
    final id = detail.provider;
    if (Catalogue.isId(id)) {
      return Catalogue.fromId(id)?.mode == ContentMode.video;
    }
    return id.contentMode == ContentMode.video;
  }

  @override
  State<TrackingRow> createState() => _TrackingRowState();
}

class _TrackingRowState extends State<TrackingRow> {
  @override
  Widget build(BuildContext context) {
    final anilist = getIt<AnilistService>();
    final mal = getIt<MalService>();
    final applies = TrackingRow.applies(widget.detail);
    final lines = <Widget>[
      if (applies && anilist.isConnected) _AnilistLine(detail: widget.detail),
      if (applies && mal.isConnected && TrackingRow.malApplies(widget.detail))
        _MalLine(detail: widget.detail),
      if (getIt.isRegistered<TraktService>() &&
          getIt<TraktService>().isConnected &&
          TrackingRow.traktApplies(widget.detail))
        _TraktLine(detail: widget.detail),
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < lines.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            lines[i],
          ],
        ],
      ),
    );
  }
}

class _AnilistLine extends StatefulWidget {
  const _AnilistLine({required this.detail});

  final DetailEntity detail;

  @override
  State<_AnilistLine> createState() => _AnilistLineState();
}

class _AnilistLineState extends State<_AnilistLine> {
  AnilistEntryState? _state;
  bool _busy = false;
  bool _failed = false;

  int? get _mediaId =>
      widget.detail.record?.anilistId ??
      getIt<AnilistLinkStore>().mediaIdFor(
        widget.detail.provider,
        widget.detail.contentUrl,
      );

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = _mediaId;
    final token = getIt<AnilistService>().token;
    if (id == null || token == null) return;
    // Back to the waiting state before the second attempt, so the row stops
    // offering Retry while the retry is in the air. What keeps the first call
    // safe is `_failed`, not `mounted`: nothing has failed yet when initState
    // runs, so this setState does not happen mid-build. (`mounted` is already
    // true inside initState — the element is mounted before it runs — so it
    // would guard nothing there.) It earns its keep for [_add], which awaits
    // this method after a write and has no check of its own, so it can arrive
    // on a page the viewer has already left; [_link] and [_edit] check
    // `mounted` at their own call site, and the Retry tap is synchronous.
    if (_failed && mounted) setState(() => _failed = false);
    try {
      final s = await getIt<AnilistService>().api.entryState(
        token: token,
        mediaId: id,
      );
      if (mounted) setState(() => _state = s);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _move(int delta) async {
    final id = _mediaId;
    final token = getIt<AnilistService>().token;
    final s = _state;
    if (id == null || token == null || s == null || _busy) return;
    final next = (s.progress + delta).clamp(0, s.totalEpisodes ?? 9999);
    if (next == s.progress) return;
    // Painted before the request: the number moves under the finger, and a
    // failed write puts it back.
    setState(() {
      _busy = true;
      _state = AnilistEntryState(
        onList: true,
        progress: next,
        status: s.status,
        totalEpisodes: s.totalEpisodes,
      );
    });
    try {
      final total = s.totalEpisodes;
      final saved = await getIt<AnilistService>().api.saveProgress(
        token: token,
        mediaId: id,
        progress: next,
        status: total != null && next >= total
            ? AnilistStatus.completed.value
            : (s.status == null || s.status == AnilistStatus.planning.value
                  ? AnilistStatus.current.value
                  : null),
      );
      if (mounted) {
        setState(
          () => _state = AnilistEntryState(
            onList: true,
            progress: saved.progress,
            status: saved.status,
            totalEpisodes: total,
          ),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _state = s);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Adding opens the whole entry rather than writing "Watching" behind
  /// the viewer's back: the status is theirs to pick, and a score or a
  /// number already watched belongs in the same step.
  Future<void> _add() => _edit();

  Future<void> _link() async {
    await AnilistLinkSheet.show(
      context,
      provider: widget.detail.provider,
      contentUrl: widget.detail.contentUrl,
      title: widget.detail.title,
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;
    final linked = _mediaId != null;
    // The read never landed, so there is no entry to edit and nothing true to
    // say about it. The row becomes the one thing that can help: try again.
    final failed = _failed && s == null;
    return _TrackerLine(
      logo: const AnilistLogo(size: 26, radius: 7),
      accent: kAnilistBlue,
      name: 'AniList',
      status: !linked || failed || s == null
          ? null
          : !s.onList
          ? 'detail.not_on_list'.tr()
          : _statusLabel(s.status, manga: TrackingRow.isManga(widget.detail)),
      loading: linked && !failed && s == null,
      progress: s != null && s.onList ? s.progress : null,
      total: s?.totalEpisodes,
      busy: _busy,
      onLess: s != null && s.onList && s.progress > 0 ? () => _move(-1) : null,
      onMore:
          s != null &&
              s.onList &&
              (s.totalEpisodes == null || s.progress < s.totalEpisodes!)
          ? () => _move(1)
          : null,
      onTap: failed
          ? _load
          : !linked
          ? _link
          : (s != null && !s.onList ? _add : _edit),
      action: failed
          ? 'general.retry'.tr()
          : !linked
          ? 'detail.anilist_track'.tr()
          : (s != null && !s.onList ? 'detail.add_to_list'.tr() : null),
    );
  }

  /// The whole entry — status, score, a bigger jump, the way off the list.
  Future<void> _edit() async {
    final s = _state;
    final id = _mediaId;
    final token = getIt<AnilistService>().token;
    if (s == null || id == null || token == null) return;
    await TrackingSheet.show(
      context,
      editor: _AnilistEditor(
        mediaId: id,
        token: token,
        isManga: TrackingRow.isManga(widget.detail),
      ),
      title: widget.detail.title,
      entry: TrackerEntry(
        status: s.status,
        progress: s.progress,
        total: s.totalEpisodes,
        score: s.score,
      ),
    );
    if (mounted) _load();
  }

  static String _statusLabel(String? raw, {bool manga = false}) {
    for (final st in AnilistStatus.values) {
      if (st.value == raw) return _anilistLabel(st, manga: manga);
    }
    return raw ?? '';
  }
}

/// "Reading" where a manga is concerned: AniList's CURRENT is one status
/// for both, and the verb is the only thing that differs.
String _anilistLabel(AnilistStatus st, {required bool manga}) {
  if (!manga) return st.labelKey.tr();
  return switch (st) {
    AnilistStatus.current => 'detail.status_reading'.tr(),
    AnilistStatus.repeating => 'detail.status_rereading'.tr(),
    _ => st.labelKey.tr(),
  };
}

class _AnilistEditor implements TrackerEditor {
  const _AnilistEditor({
    required this.mediaId,
    required this.token,
    required this.isManga,
  });

  final int mediaId;
  final String token;
  @override
  final bool isManga;

  AnilistApi get _api => getIt<AnilistService>().api;

  @override
  String get name => 'AniList';
  @override
  Widget get logo => const AnilistLogo(size: 28, radius: 8);
  @override
  Color get accent => kAnilistBlue;
  @override
  String get saveFailed => 'anilist.save_failed'.tr();

  @override
  List<TrackerStatus> get statuses => [
    for (final st in AnilistStatus.values)
      TrackerStatus(st.value, _anilistLabel(st, manga: isManga)),
  ];

  @override
  Future<TrackerEntry?> load() async {
    final s = await _api.entryState(token: token, mediaId: mediaId);
    if (s == null) return null;
    return TrackerEntry(
      status: s.status,
      progress: s.progress,
      total: s.totalEpisodes,
      score: s.score,
    );
  }

  @override
  Future<TrackerEntry> save(
    TrackerEntry current, {
    String? status,
    int? progress,
    int? score,
  }) async {
    final saved = await _api.saveProgress(
      token: token,
      mediaId: mediaId,
      progress: progress,
      status: status,
      score: score,
    );
    return TrackerEntry(
      status: saved.status,
      progress: saved.progress,
      total: current.total,
      score: saved.score ?? current.score,
    );
  }

  @override
  Future<void> remove(TrackerEntry current) async {
    // Deleting takes the row's id, which the page's state may not carry;
    // one read gets it.
    final s = await _api.entryState(token: token, mediaId: mediaId);
    final entryId = s?.entryId;
    if (entryId == null) return;
    await _api.deleteEntry(token: token, entryId: entryId);
  }
}

class _MalLine extends StatefulWidget {
  const _MalLine({required this.detail});

  final DetailEntity detail;

  @override
  State<_MalLine> createState() => _MalLineState();
}

class _MalLineState extends State<_MalLine> {
  MalEntryState? _state;
  bool _busy = false;
  bool _failed = false;

  int? get _animeId =>
      widget.detail.record?.malId ??
      getIt<MalLinkStore>().mediaIdFor(
        widget.detail.provider,
        widget.detail.contentUrl,
      );

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = _animeId;
    final token = getIt<MalService>().token;
    if (id == null || token == null) return;
    // See the AniList line: Retry has to stop offering itself while the retry
    // is running, and `_failed` — false until a read has actually failed — is
    // what keeps the call from initState from running a setState mid-build.
    // `mounted` is belt and braces on this line: every caller here either runs
    // synchronously or has just checked it. Kept so the two lines read the
    // same, and because the next caller may not.
    if (_failed && mounted) setState(() => _failed = false);
    try {
      final s = await getIt<MalService>().api.entryState(
        token: token,
        animeId: id,
      );
      if (mounted) setState(() => _state = s);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _move(int delta) async {
    final id = _animeId;
    final token = getIt<MalService>().token;
    final s = _state;
    if (id == null || token == null || s == null || _busy) return;
    final next = (s.watchedEpisodes + delta).clamp(0, s.totalEpisodes ?? 9999);
    if (next == s.watchedEpisodes) return;
    setState(() {
      _busy = true;
      _state = MalEntryState(
        watchedEpisodes: next,
        status: s.status ?? MalStatus.watching,
        totalEpisodes: s.totalEpisodes,
      );
    });
    try {
      final total = s.totalEpisodes;
      final saved = await getIt<MalService>().api.updateProgress(
        token: token,
        animeId: id,
        episodes: next,
        status: total != null && next >= total
            ? MalStatus.completed
            : (s.status == null || s.status == MalStatus.planToWatch
                  ? MalStatus.watching
                  : null),
      );
      // The update answers with the entry, not the anime, so the episode
      // total is not in it; keep the one already known or "5/14" turns into
      // "5" the moment it is touched.
      if (mounted) {
        setState(
          () => _state = MalEntryState(
            watchedEpisodes: saved.watchedEpisodes,
            status: saved.status,
            totalEpisodes: saved.totalEpisodes ?? total,
            isRewatching: saved.isRewatching,
          ),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _state = s);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _link() async {
    await MalLinkSheet.show(
      context,
      provider: widget.detail.provider,
      contentUrl: widget.detail.contentUrl,
      title: widget.detail.title,
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;
    final linked = _animeId != null;
    final onList = s != null && s.status != null;
    final failed = _failed && s == null;
    return _TrackerLine(
      logo: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: kMalBlue,
          borderRadius: BorderRadius.circular(6),
        ),
        alignment: Alignment.center,
        child: const Text(
          'MAL',
          style: TextStyle(
            color: Colors.white,
            fontSize: 9,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
      accent: kMalBlue,
      name: 'MyAnimeList',
      status: !linked || failed || s == null
          ? null
          : !onList
          ? 'detail.not_on_list'.tr()
          : _statusLabel(s.status!),
      loading: linked && !failed && s == null,
      progress: onList ? s.watchedEpisodes : null,
      total: s?.totalEpisodes,
      busy: _busy,
      onLess: onList && s.watchedEpisodes > 0 ? () => _move(-1) : null,
      onMore:
          onList &&
              (s.totalEpisodes == null || s.watchedEpisodes < s.totalEpisodes!)
          ? () => _move(1)
          : null,
      onTap: failed
          ? _load
          : !linked
          ? _link
          : _edit,
      action: failed
          ? 'general.retry'.tr()
          : !linked
          ? 'mal.track'.tr()
          : (s != null && !onList ? 'detail.add_to_list'.tr() : null),
    );
  }

  Future<void> _edit() async {
    final s = _state;
    final id = _animeId;
    final token = getIt<MalService>().token;
    if (s == null || id == null || token == null) return;
    await TrackingSheet.show(
      context,
      editor: _MalEditor(animeId: id, token: token),
      title: widget.detail.title,
      entry: TrackerEntry(
        // Not on the list: no status, so the sheet asks for one.
        status: s.isNew ? null : s.status,
        progress: s.watchedEpisodes,
        total: s.totalEpisodes,
        score: s.score,
      ),
    );
    if (mounted) _load();
  }

  static String _statusLabel(String raw) => _malLabel(raw);
}

String _malLabel(String raw) => switch (raw) {
  MalStatus.watching => 'anilist.status_current'.tr(),
  MalStatus.completed => 'anilist.status_completed'.tr(),
  MalStatus.onHold => 'anilist.status_paused'.tr(),
  MalStatus.dropped => 'anilist.status_dropped'.tr(),
  MalStatus.planToWatch => 'anilist.status_planning'.tr(),
  _ => raw,
};

class _MalEditor implements TrackerEditor {
  const _MalEditor({required this.animeId, required this.token});

  final int animeId;
  final String token;

  @override
  bool get isManga => false;
  @override
  String get name => 'MyAnimeList';
  @override
  Widget get logo => const MalLogo(size: 28, radius: 8);
  @override
  Color get accent => kMalBlue;
  @override
  String get saveFailed => 'mal.save_failed'.tr();

  @override
  List<TrackerStatus> get statuses => [
    for (final v in const [
      MalStatus.watching,
      MalStatus.planToWatch,
      MalStatus.completed,
      MalStatus.onHold,
      MalStatus.dropped,
    ])
      TrackerStatus(v, _malLabel(v)),
  ];

  @override
  Future<TrackerEntry?> load() async {
    final s = await getIt<MalService>().api.entryState(
      token: token,
      animeId: animeId,
    );
    if (s == null) return null;
    return TrackerEntry(
      status: s.status,
      progress: s.watchedEpisodes,
      total: s.totalEpisodes,
      score: s.score,
    );
  }

  @override
  Future<TrackerEntry> save(
    TrackerEntry current, {
    String? status,
    int? progress,
    int? score,
  }) async {
    final saved = await getIt<MalService>().api.updateListStatus(
      token: token,
      animeId: animeId,
      status: status,
      episodes: progress,
      score: score,
      totalEpisodes: current.total,
    );
    return TrackerEntry(
      status: saved.status ?? current.status,
      progress: saved.watchedEpisodes,
      total: current.total,
      score: saved.score ?? current.score,
    );
  }

  @override
  Future<void> remove(TrackerEntry current) =>
      getIt<MalService>().api.deleteEntry(token: token, animeId: animeId);
}

/// One tracker, one line: logo, name, status, progress, − +.
/// This title on Trakt: watched or how far through, the watchlist and the
/// viewer's rating — and the sheet that changes them. A title Trakt was not
/// matched to offers to link it by hand.
class _TraktLine extends StatefulWidget {
  const _TraktLine({required this.detail});

  final DetailEntity detail;

  @override
  State<_TraktLine> createState() => _TraktLineState();
}

class _TraktLineState extends State<_TraktLine> {
  final TraktService _service = getIt<TraktService>();
  TraktMedia? _media;
  TraktState? _state;
  bool _resolving = true;
  bool _failed = false;

  DetailEntity get _d => widget.detail;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final clientId = _service.clientId;
    final token = _service.token;
    if (clientId == null || token == null) return;
    if (mounted) {
      setState(() {
        _failed = false;
        _resolving = _media == null;
      });
    }
    try {
      final link = await getIt<TraktTracker>().resolve(
        provider: _d.provider,
        contentUrl: _d.contentUrl,
        title: _d.title,
        isSerial: _d.isSerial,
        year: _d.year,
        tmdbId: _d.record?.tmdbId ?? _d.tmdbId,
      );
      if (!mounted) return;
      if (link == null) {
        setState(() => _resolving = false);
        return;
      }
      final media = TraktMedia(
        kind: link.kind,
        traktId: link.traktId,
        title: link.title,
        year: link.year,
      );
      final state = await _service.api.state(
        media,
        clientId: clientId,
        token: token,
      );
      if (!mounted) return;
      setState(() {
        _media = media;
        _state = state;
        _resolving = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _failed = true;
          _resolving = false;
        });
      }
    }
  }

  Future<void> _link() async {
    final link = await TraktLinkSheet.show(
      context,
      provider: _d.provider,
      contentUrl: _d.contentUrl,
      title: _d.title,
      isSerial: _d.isSerial,
    );
    if (link != null && mounted) {
      setState(() => _media = null);
      _load();
    }
  }

  Future<void> _open() async {
    final media = _media;
    final s = _state;
    if (media == null) return;
    final hub = TraktHubController(service: _service);
    await TraktItemSheet.show(
      context,
      entry: TraktEntry(media: media, rating: s?.rating),
      controller: hub,
      inWatchlist: s?.inWatchlist,
      extraActions: [
        TraktSheetAction(
          icon: Icons.link_rounded,
          label: 'trakt.link_change'.tr(),
          run: () async {
            await _link();
            return null;
          },
        ),
      ],
    );
    hub.dispose();
    if (mounted) _load();
  }

  String? get _status {
    final s = _state;
    final m = _media;
    if (s == null || m == null) return null;
    final parts = <String>[
      if (m.isMovie)
        s.movieWatched
            ? 'trakt.status_watched'.tr()
            : (s.inWatchlist
                  ? 'trakt.status_watchlist'.tr()
                  : 'trakt.status_not_watched'.tr())
      else if (s.watchedEpisodes > 0)
        'trakt.status_episodes'.tr(
          args: ['${s.watchedEpisodes}', '${s.airedEpisodes ?? '?'}'],
        )
      else if (s.inWatchlist)
        'trakt.status_watchlist'.tr()
      else
        'trakt.status_not_watched'.tr(),
      if (s.rating != null) '♥ ${s.rating}',
    ];
    return parts.join('  ·  ');
  }

  @override
  Widget build(BuildContext context) {
    final linked = _media != null;
    return _TrackerLine(
      logo: const TraktLogo(size: kDetailRowLogoSize),
      accent: kTraktRed,
      name: 'Trakt',
      status: _status,
      loading: _resolving,
      progress: null,
      total: null,
      busy: false,
      onLess: null,
      onMore: null,
      onTap: _failed ? _load : (linked ? _open : _link),
      action: _failed
          ? 'general.retry'.tr()
          : (!_resolving && !linked ? 'trakt.link_action'.tr() : null),
    );
  }
}

class _TrackerLine extends StatelessWidget {
  const _TrackerLine({
    required this.logo,
    required this.accent,
    required this.name,
    required this.status,
    required this.loading,
    required this.progress,
    required this.total,
    required this.busy,
    required this.onLess,
    required this.onMore,
    required this.onTap,
    required this.action,
  });

  final Widget logo;
  final Color accent;
  final String name;

  /// Null when there is nothing true to say: the title is not linked on this
  /// tracker yet, the read has not come back, or it failed outright.
  final String? status;

  /// The read is still in the air. Draws the placeholder that stands in for a
  /// status, which is a shape rather than a value and so is kept out of the
  /// spoken line — a screen reader must not read a row as if it knows where
  /// you are when it does not.
  final bool loading;
  final int? progress;
  final int? total;
  final bool busy;
  final VoidCallback? onLess;
  final VoidCallback? onMore;
  final VoidCallback onTap;

  /// A verb to show instead of the counter: "Track on AniList", "Add to
  /// list". Null when the counter is the content.
  final String? action;

  @override
  Widget build(BuildContext context) {
    final showsCounter = progress != null;
    // Grows with the text scaler instead of clipping at it. The counter used
    // to sit in a fixed 52px box, which is exactly wide enough for "12/24" at
    // the default size and not for "121/220" at any size above it.
    final scale = MediaQuery.textScalerOf(context);
    return DetailRowShell(
      onTap: onTap,
      child: Row(
        children: [
          logo,
          const SizedBox(width: 10),
          DetailRowTitle(
            name: name,
            // The placeholder is a shape standing in for a value, so it is on
            // screen and not in the spoken line: a reader must not announce a
            // position the app has not read yet.
            status: status ?? (loading ? '…' : null),
            spokenStatus: status ?? '',
          ),
          if (action != null) ...[
            const SizedBox(width: 8),
            // Shared with the source row above, and neutral rather than tinted
            // with each tracker's blue — MyAnimeList's is dark enough that the
            // old brand-tinted pill read as disabled directly beneath
            // AniList's, which read as enabled.
            DetailRowAction(label: action!, onTap: onTap),
          ] else if (showsCounter) ...[
            _Step(icon: Icons.remove_rounded, onTap: busy ? null : onLess),
            SizedBox(
              width: scale.scale(total != null ? 52 : 34),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 120),
                    opacity: busy ? 0.4 : 1,
                    child: Text(
                      total != null ? '$progress/$total' : '$progress',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  // The number moved the instant the button was pressed;
                  // this hairline under it is the only thing that says the
                  // tracker has not agreed yet. Its box is always there, so
                  // the row does not jump when a write starts.
                  SizedBox(
                    height: 2,
                    child: busy
                        ? LinearProgressIndicator(
                            minHeight: 2,
                            color: accent,
                            backgroundColor: Colors.transparent,
                          )
                        : null,
                  ),
                ],
              ),
            ),
            _Step(icon: Icons.add_rounded, onTap: busy ? null : onMore),
          ],
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      icon: Icon(icon, size: 20),
      visualDensity: VisualDensity.compact,
      // 36 was under every touch-target guideline there is, on the two
      // controls most likely to be pressed repeatedly and in a hurry.
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      padding: EdgeInsets.zero,
      color: AppColors.textPrimary,
      disabledColor: AppColors.textHint,
    );
  }
}
