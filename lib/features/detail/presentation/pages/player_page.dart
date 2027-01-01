import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/extensions/source_name.dart';
import 'package:soplay/core/player/media_segment_relay.dart';
import 'package:soplay/core/player/player_dock.dart';
import 'package:soplay/core/player/solo_sound.dart';
import 'package:soplay/core/player/weak_pc.dart';
import 'package:soplay/features/detail/domain/playback/desktop_memory.dart';
import 'package:soplay/features/detail/presentation/widgets/desktop_loading_still.dart';
import 'package:soplay/features/detail/presentation/widgets/desktop_seek_hover.dart';
import 'package:soplay/features/detail/presentation/widgets/select_builder.dart';
import 'package:soplay/features/search/data/source_health_store.dart';
import 'package:soplay/features/download/presentation/widgets/download_choice_sheet.dart';
import 'package:soplay/core/system/share_sheet.dart';
import 'package:path_provider/path_provider.dart';
import 'package:soplay/core/player/hls_variants.dart';
import 'package:soplay/core/player/quality_preference.dart';
import 'package:soplay/core/player/download_server.dart';
import 'package:soplay/core/player/range_relay.dart';
import 'package:soplay/core/player/stream_cloudflare.dart';
import 'package:soplay/core/player/url_signer.dart';
import 'package:soplay/features/support/data/support_models.dart';
import 'package:soplay/core/analytics/analytics.dart';
import 'package:soplay/core/player/color_profile.dart';
import 'package:soplay/core/player/shader_presets.dart';
import 'package:soplay/core/player/shader_store.dart';
import 'package:soplay/features/detail/data/title_prefs_store.dart';
import 'package:soplay/features/progress/data/watch_time_uploader.dart';
import 'package:soplay/features/stats/data/watch_stats_store.dart';
import 'package:soplay/core/network/external_dio.dart';
import 'package:soplay/core/network/cf_bypass_service.dart';
import 'package:soplay/core/network/media_request_headers.dart';
import 'package:soplay/core/network/user_agent.dart';
import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:file_picker/file_picker.dart';

import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:gal/gal.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:dart_cast/dart_cast.dart';
import 'package:soplay/core/cast/cast_controller.dart';
import 'package:soplay/core/cast/cast_handoff.dart';
import 'package:soplay/core/subtitles/subtitle_auto_translate.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/discord/discord_activity.dart';
import 'package:soplay/core/discord/discord_presence_service.dart';
import 'package:soplay/core/diagnostics/log_viewer_sheet.dart';
import 'package:soplay/core/diagnostics/player_log.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/player/external_player.dart';
import 'package:soplay/core/player/local_hls_proxy.dart';
import 'package:soplay/core/player/player_engine.dart';
import 'package:soplay/core/player/player_video_track.dart';
import 'package:soplay/core/player/source_ladder.dart';
import 'package:soplay/features/detail/domain/services/prepared_stream.dart';
import 'package:soplay/features/detail/domain/download_choices.dart';
import 'package:soplay/features/detail/domain/player_affordances.dart';
import 'package:soplay/features/detail/domain/playback/channel_retries.dart';
import 'package:soplay/features/detail/domain/playback/episode_window.dart';
import 'package:soplay/features/detail/domain/playback/desktop_mouse.dart';
import 'package:soplay/features/detail/domain/playback/desktop_volume.dart';
import 'package:soplay/features/detail/domain/playback/end_of_stream.dart';
import 'package:soplay/features/detail/domain/playback/frozen_watch.dart';
import 'package:soplay/features/detail/domain/playback/lock_pill.dart';
import 'package:soplay/features/detail/domain/playback/tap_seek.dart';
import 'package:soplay/core/player/mpv_auto_quality.dart';
import 'package:soplay/features/detail/domain/history_episode.dart';
import 'package:soplay/features/detail/domain/playback/kept_place.dart';
import 'package:soplay/features/detail/domain/playback/playback_fault.dart';
import 'package:soplay/features/detail/domain/playback/retry_policy.dart';
import 'package:soplay/features/detail/domain/playback/skip_offers.dart';
import 'package:soplay/features/detail/domain/playback/subtitle_episode.dart';
import 'package:soplay/features/detail/domain/playback/wakelock_holds.dart';
import 'package:soplay/features/detail/domain/playback/player_system_policy.dart';
import 'package:soplay/core/system/system_controls.dart';
import 'package:soplay/features/detail/domain/playback/watch_progress.dart';
import 'package:soplay/features/detail/domain/player_controls_layout.dart';
import 'package:soplay/features/detail/domain/playback/party_rules.dart';
import 'package:soplay/features/detail/domain/playback/player_info_fields.dart';
import 'package:soplay/features/detail/domain/playback/playback_readout.dart';
import 'package:soplay/core/player/stream_warnings.dart';
import 'package:soplay/core/player/webview_stream_extractor.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/app_lock/presentation/app_lock_gate.dart';
import 'package:soplay/core/widgets/server_badge.dart';
import 'package:soplay/core/system/app_orientation.dart';
import 'package:soplay/core/system/desktop_window.dart';
import 'package:soplay/core/system/mini_window_place.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/system/star_prompt.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/glass/glass_hold.dart';
import 'package:soplay/core/glass/media_glass.dart';
import 'package:soplay/core/glass/glass_sense.dart';
import 'package:soplay/core/native/native_bar_layout.dart' show BarSpread;
import 'package:soplay/core/native/native_controls_gate.dart';
import 'package:soplay/core/native/player_controls_style.dart';
import 'package:soplay/core/native/native_glass_bar.dart';
import 'package:soplay/core/native/sf_symbols.dart';
import 'package:soplay/features/detail/presentation/widgets/desktop_player_keys.dart';
import 'package:soplay/features/detail/presentation/widgets/desktop_player_menu.dart';
import 'package:soplay/features/detail/presentation/widgets/desktop_video_mouse.dart';
import 'package:soplay/features/detail/presentation/widgets/player_control_face.dart';
import 'package:soplay/features/detail/presentation/widgets/player_menus.dart';
import 'package:soplay/features/detail/presentation/widgets/player_sheet_look.dart';
import 'package:soplay/features/anilist/data/anilist_tracker.dart';
import 'package:soplay/features/archive/data/archive_bridge.dart';
import 'package:soplay/features/mal/data/mal_tracker.dart';
import 'package:soplay/features/cloudflare/cloudflare_solver.dart';
import 'package:soplay/features/cloudflare/cloudflare_solver_page.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/services/alternate_source_service.dart'
    show SeasonEpisode;
import 'package:soplay/features/detail/domain/entities/media_resolve_entity.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/detail/domain/entities/extractor_config_entity.dart';
import 'package:soplay/features/detail/domain/entities/player_args.dart';
import 'package:soplay/core/subtitles/online_subtitles_service.dart';
import 'package:soplay/core/subtitles/subtitle_translation_service.dart';
import 'package:soplay/core/subtitles/subtitle_parser.dart';
import 'package:soplay/features/detail/domain/entities/subtitle_entity.dart';
import 'package:soplay/features/detail/domain/entities/subtitle_style.dart';
import 'package:soplay/features/detail/domain/entities/thumbnails_entity.dart';
import 'package:soplay/core/preview/frame_preview_service.dart';
import 'package:soplay/features/detail/domain/scrub_curve.dart';
import 'package:soplay/features/trakt/data/trakt_tracker.dart';
import 'package:soplay/features/detail/domain/entities/video_source_entity.dart';
import 'package:soplay/features/detail/domain/video_option_groups.dart';
import 'package:soplay/features/detail/domain/vtt_thumbnails.dart';
import 'package:soplay/features/detail/domain/usecases/resolve_media_usecase.dart';
import 'package:soplay/features/detail/data/aniskip_service.dart';
import 'package:soplay/features/detail/presentation/pages/player_controls_page.dart';
import 'package:soplay/features/detail/presentation/widgets/subtitle_size_control.dart';
import 'package:soplay/features/detail/presentation/widgets/player_top_bar_row.dart';
import 'package:soplay/features/detail/presentation/widgets/player_transport_row.dart';
import 'package:soplay/features/detail/presentation/widgets/alternate_source_sheet.dart';
import 'package:soplay/features/detail/domain/services/source_failover.dart';
import 'package:soplay/features/detail/presentation/widgets/source_failover_countdown.dart';
import 'package:soplay/features/detail/presentation/widgets/player_info_fields_sheet.dart';
import 'package:soplay/features/streak/data/streak_service.dart';
import 'package:soplay/features/streak/presentation/dialogs/streak_milestone_dialog.dart';
import 'package:soplay/features/download/domain/entities/download_request.dart';
import 'package:soplay/features/download/data/subtitle_sidecar.dart';
import 'package:soplay/features/download/domain/usecases/enqueue_download_usecase.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';
import 'package:soplay/features/download/presentation/download_messages.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/watch_party/data/watch_party_service.dart';
import 'package:soplay/features/watch_party/domain/party_resolve_gate.dart';
import 'package:soplay/features/watch_party/presentation/widgets/party_plugin_required_view.dart';
import 'package:soplay/features/watch_party/domain/entities/party_content.dart';
import 'package:soplay/features/watch_party/domain/entities/party_playback.dart';
import 'package:soplay/features/watch_party/domain/entities/party_state.dart';
import 'package:soplay/features/watch_party/presentation/party_entry.dart';
import 'package:soplay/features/watch_party/presentation/widgets/party_reactions_bar.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:soplay/core/player/media_controller.dart';
import 'package:soplay/core/player/dash_manifest.dart';
import 'package:soplay/features/history/data/history_sync_service.dart';
import 'package:soplay/features/moments/data/moments_service.dart';
import 'package:soplay/features/moments/domain/moment.dart';
import 'package:soplay/features/live_tv/presentation/widgets/live_guide_sheet.dart';
import 'package:soplay/core/torrent/torrent_engine.dart';
import 'package:soplay/core/torrent/torrent_stream_url.dart';
import 'package:soplay/features/torrent/presentation/torrent_playback.dart';
import 'package:soplay/features/torrent/presentation/widgets/torrent_stats_overlay.dart';
import 'package:soplay/features/jellyfin/data/jellyfin_reporter.dart';
import 'package:soplay/features/automation/data/auto_download_service.dart';
import 'package:soplay/features/automation/data/automation_settings.dart';
import 'package:soplay/features/automation/domain/prefetch_slot.dart';
import 'package:soplay/features/comments/data/datasources/timed_reactions_data_source.dart';
import 'package:soplay/features/comments/data/social_playback_prefs.dart';
import 'package:soplay/features/comments/domain/episode_key.dart';
import 'package:soplay/features/comments/domain/timed_reactions.dart';
import 'package:soplay/features/comments/presentation/widgets/episode_comments_sheet.dart';
import 'package:soplay/features/comments/presentation/widgets/reaction_heatmap.dart';
import 'package:soplay/features/comments/presentation/widgets/reaction_lane.dart';
import 'package:soplay/features/comments/presentation/widgets/reaction_picker.dart';
import 'package:soplay/features/detail/domain/entities/external_links.dart';
import 'package:soplay/features/detail/presentation/widgets/external_links_sheet.dart';

part 'player_page.models.dart';
part 'player_page.widgets.dart';
part 'player_page.media.dart';
part 'player_page.controls.dart';
part 'player_page.panels.dart';
part 'player_page.subtitles.dart';
part 'player_page.gestures.dart';
part 'player_page.history.dart';
part 'player_page.pip.dart';
part 'player_page.mini.dart';
part 'player_page.moments.dart';
part 'player_page.sleep.dart';
part 'player_page.cast.dart';
part 'player_page.aniskip.dart';
part 'player_page.party.dart';
part 'player_page.tv.dart';
part 'player_page.jellyfin.dart';
part 'player_page.upnext.dart';
part 'player_page.reactions.dart';
part 'player_page.menus.dart';
part 'player_page.sheets.dart';
part 'player_page.system.dart';
part 'player_page.toast.dart';
part 'player_page.desktop.dart';

/// Hard ceiling on auto-retries per episode — see [_PlayerPageState._lifetimeRetries].
const int _kMaxLifetimeRetries = RetryPolicy.maxLifetimeRetries;

/// Reconnect budget for a live broadcast, which is a different problem.
///
/// A film either plays or is broken, so four attempts in a session is generous.
/// A channel drops — a segment gap, a CDN failing over, a phone changing
/// network — and the only correct response is to reconnect and keep watching.
/// Four in a two-hour evening meant the player gave up permanently on something
/// that was working again seconds later.
const int _kMaxLiveRetries = RetryPolicy.maxLiveRetries;

/// How long to wait before reconnecting a dropped channel, by attempt.
///
/// Fast enough that a blip is invisible, and backing off so a channel that is
/// genuinely off air is not hammered all evening.
Duration _liveRetryBackoff(int attempt) => RetryPolicy.liveBackoff(attempt);

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.args});
  final PlayerArgs args;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  int _mediaGeneration = 0;

  final ResolveMediaUseCase _resolve = getIt<ResolveMediaUseCase>();
  final HiveService _hive = getIt<HiveService>();
  final HistoryService _history = getIt<HistoryService>();

  // Playback preferences, snapshotted in initState. Settings → Player is not
  // reachable while the player is open, so re-reading Hive would only cost —
  // and _onPanUpdate runs on every drag frame, where a per-frame box lookup is
  // exactly the kind of thing that shows up as jank.
  late final int _seekSeconds;
  late final double _longPressBoost;
  late final bool _brightnessGestureEnabled;
  late final bool _volumeGestureEnabled;

  /// How far one double-tap / seek-button / arrow-key press jumps.
  Duration get _seekStep => Duration(seconds: _seekSeconds);

  /// AniSkip: opening/ending intervals for the CURRENT episode, the offer
  /// currently on screen, and which types have already been used or declined.
  /// Which skip offer belongs on screen, and which have been used.
  ///
  /// Was `_skipIntervals` plus a `_skipsTaken` set, with the ten-second offer
  /// window as a private constant on an extension. See [SkipOffers].
  final SkipOffers _skips = SkipOffers();
  SkipInterval? _activeSkip;

  /// Sleep timer: the moment playback should stop, or null when unarmed.
  /// [_sleepAtEpisodeEnd] is the other arming mode — see player_page.sleep.dart.
  Timer? _sleepTicker;
  DateTime? _sleepDeadline;
  bool _sleepAtEpisodeEnd = false;

  /// The next episode's prefetch key when it turned out to be downloaded, so
  /// the per-tick check does not stat the file again. See _maybePrefetchNext.
  String? _prefetchLocalKey;

  final PrefetchSlot<MediaResolveEntity> _nextResolve =
      PrefetchSlot<MediaResolveEntity>();

  /// "Cancel" on the Up next prompt: this episode ends without advancing.
  bool _upNextDismissed = false;

  bool _isPip = false;

  /// Where iOS's floating window or the television has got to, null while the
  /// picture is here.
  Duration? _awayAt;

  /// What that is playing: this page may have moved on to something else.
  String? _awayUrl;
  StreamSubscription<Duration>? _castPlace;

  /// The app went to the background with that window up.
  bool _leftUnderIosPip = false;

  /// Desktop picture-in-picture: the window is the small always-on-top
  /// player. [_isPip] is set with it, which hides the full controls.
  bool _desktopMini = false;

  /// Picture-in-picture inside the app: this page is the corner player over
  /// whatever screen the viewer moved on to (see [PlayerDock]).
  /// [_isPip] is set with it, as for [_desktopMini], which hides the full
  /// controls.
  bool _docked = false;

  /// The window floated above the other apps by itself, when the viewer
  /// switched away from a corner player (see [_floatWhenLeaving]). Leaving
  /// the floating window puts the picture back in the corner it came from.
  bool _floatedFromDock = false;

  /// Whether the picture was upright when it was docked, null while it had
  /// no size yet.
  bool? _dockedVertical;

  /// The corner player as a phone has it (see player_page.mini.dart).
  bool get _phoneDocked => _docked && PlayerDock.onPhone;

  /// Either compact form: the always-on-top window or the corner player.
  bool get _compact => _desktopMini || _docked;

  /// The desktop key handler's node, held so docking can let go of the
  /// keyboard and a click on the corner player can take it back.
  final FocusNode _keyFocus = FocusNode(debugLabel: 'desktopPlayerKeys');
  final ValueNotifier<bool> _miniHover = ValueNotifier<bool>(false);
  bool _resumeAfterPause = false;
  final AppLockGate _lockGate = getIt<AppLockGate>();

  /// Android PiP, audio focus, media session and brightness bookkeeping.
  /// See player_page.system.dart.
  final AndroidPipTracker _pipTracker = AndroidPipTracker();
  final AudioFocusPolicy _audioFocusPolicy = AudioFocusPolicy();
  final BrightnessKeeper _brightnessKeeper = BrightnessKeeper();
  final MediaSessionGate _mediaGate = MediaSessionGate();
  bool _systemPlaying = false;
  bool _autoPipArmed = false;
  late final bool _autoPipSetting;
  String? _mediaMetaKey;
  bool _brightnessHandedBack = false;

  PlayerController? _controller;
  bool _preferPlatformPlayer = false;
  String? _currentQuality;
  String? _videoUrl;

  /// The url and headers a download should take while [_videoUrl] is a local
  /// proxy address that stops answering once the player closes. Only set when
  /// the upstream needs no rewriting to play (the media-segment relay): a
  /// signed or transformed CDN refuses it without the proxy.
  ({String url, Map<String, String> headers})? _downloadUpstream;

  /// The film's own address while [_videoUrl] is [RangeRelay]'s or
  /// [DownloadServer]'s, which only this device can open and only while the
  /// app runs.
  String? _relayedUrl;
  String? get _publicUrl => _relayedUrl ?? _videoUrl;

  /// The url as it was handed to `_initializeWith`, before the WebView sniff
  /// and before the local proxy rewrote it.
  ///
  /// `_videoUrl` is what the PLAYER was finally given — post-sniff,
  /// post-proxy — and every recovery path fed that back in. For a movie behind
  /// an extractor directive that means re-running the sniff on a url the sniff
  /// itself produced: the page it was told to scrape is a video file, nothing
  /// matches, and the retry fails for a reason that has nothing to do with why
  /// the first attempt did. This is the url that can usefully be re-run.
  String? _playSourceUrl;

  /// The headers that went in with [_playSourceUrl]. `_headers` is the merged
  /// post-sniff set, and feeding those back into a re-sniff sends the CDN's own
  /// headers to the embed page.
  Map<String, String> _playSourceHeaders = const {};
  String? _mediaType;

  /// What the resolve said about the media as a whole — the format hint for
  /// any source that does not state its own. See `_typeOf`.
  String? _resolvedType;

  /// What the resolve said about liveness: a provider's live-TV channel is
  /// marked there, since its playlist can report a finite DVR window.
  bool _resolvedLive = false;

  /// Torrent playback, when the source turned out to be a magnet rather than a
  /// stream. The engine is lazy — constructing it costs nothing and it never
  /// touches the native side unless a torrent link actually arrives.
  final TorrentEngine _torrentEngine = TorrentEngine();

  /// Hash of the torrent currently being streamed, so leaving the player can
  /// close the swarm connection. Without this the device keeps uploading to
  /// strangers after the viewer thinks they are done watching.
  String? _torrentHash;
  Map<String, String> _headers = const {};

  /// The headers the resolve itself came with, before any per-stream merge.
  /// What a mirror without headers of its own falls back to: [_headers] is
  /// the previous stream's merged set, and its Referer and Cloudflare cookie
  /// belong to that stream's host.
  Map<String, String> _resolveHeaders = const {};
  bool _isHls = false;

  /// A DASH manifest: neither frame decoder here reads one.
  bool _isDash = false;

  /// Fires [_schedulePreviewWarm]'s delayed start; cancelled on every change of media.
  Timer? _previewWarm;

  /// Last playing state sent to Trakt, so only changes are scrobbled.
  bool _traktPlaying = false;

  /// A remembered choice about the stream's own subtitle tracks, waiting for
  /// the tracks to be listed: a label to pick, or
  /// [TitlePrefsStore.subtitleOff]. Null once applied.
  String? _pendingEmbeddedChoice;

  /// Whether this episode's remembered height has been matched against the
  /// engine's renditions yet.
  /// The controller the remembered rendition was last applied to.
  PlayerController? _videoTrackAppliedFor;

  /// Where the stream about to open will seek to, until it has played past
  /// that. A quality or server picked during the first load read the
  /// controller's position — still zero — and restarted a resumed film from the
  /// top; and a server that cannot seek plays from the top without a word.
  Duration _pendingResume = Duration.zero;

  /// Whether the reload under way should play when it opens: what the viewer
  /// had before a quality or server switch. Null for an ordinary start, which
  /// follows the "start paused" setting.
  bool? _autoplayOverride;

  /// Paused for good, by the viewer, the sleep timer or unplugged headphones:
  /// a live stream that drops meanwhile comes back paused too.
  bool _stayPaused = false;

  /// The audio track to pick again once a reloaded stream lists its tracks:
  /// (language, title) of the one playing before the switch.
  (String?, String?)? _pendingAudioChoice;

  /// The height picked by hand this session, 0 for Auto. Outranks what is
  /// stored, so a title with no content url still keeps the pick.
  int? _manualHeight;

  /// True while the current media is a live broadcast.
  ///
  /// Seeded from what the caller SAID it is rather than guessed alone: Live TV
  /// hands the player `type: 'live'`, and a stream that is live does not stop
  /// being live because its playlist happens to report a duration. Plenty of
  /// live HLS carries a sliding DVR window, so the duration heuristic below
  /// says "not live" for real channels — which drew a scrub bar on something
  /// unscrubbable, ran frame-preview extraction against an endless stream, and
  /// treated the live edge as the end of the file.
  bool _isLive = false;
  List<VideoSourceEntity> _videoSources = const [];

  /// Server-sent headless-WebView sniff directive for the CURRENT media, or null.
  ///
  /// Held as state rather than threaded through [_initializeWith]'s eight call
  /// sites: quality switches, party sync and retries all re-enter that method
  /// and every one of them needs the same directive.
  ///
  /// It is a capability description, never a provider name — a source whose real
  /// manifest only exists once the page's own JS has run carries this, and the
  /// player treats them all identically. Adding such a provider is a backend-only
  /// change.
  ExtractorConfigEntity? _extractorConfig;
  int _currentSourceIndex = -1;

  /// Master playlists already read for their renditions, so switching back to a
  /// server does not refetch its manifest.
  final Set<String> _expandedMasters = <String>{};

  /// Renditions parsed out of a master. Already streams, so a switch to one
  /// must not go back through the page sniff its master needed.
  final Set<String> _variantUrls = <String>{};

  /// Mirrors already attempted for what is on screen, by url.
  ///
  /// This was a single `_autoFallbackUsed` bool, which is why a five-mirror
  /// title gave up after the second: one fallback, latched. Urls rather than
  /// indices because `_loadEpisode` REBUILDS the candidate list on every
  /// re-resolve, and the retry path re-resolves — an index does not survive
  /// that, so the walk used to restart at the top and loop.
  final Set<String> _triedSourceUrls = <String>{};

  /// Set when a mirror failed to DECODE, so sibling mirrors in the same codec
  /// sink to the back of the ladder. Cleared wherever the ladder resets.
  String? _decoderAvoidCodec;

  /// Pinch zoom over the video, 1.0 = untouched.
  ///
  /// Separate from [_PlayerFit], which snaps to three presets. Fit answers
  /// "how should this frame sit in this window"; zoom answers "I want to crop
  /// these bars away by exactly this much", which no preset can. Session-only
  /// and reset on every new episode — a crop tuned for a 2.39:1 film is wrong
  /// for the 16:9 episode after it.
  ///
  /// A notifier rather than a field, because a pinch moves it on every pointer
  /// sample and `setState` rebuilt the whole ~20-layer player Stack for each
  /// one — the controls overlay, the subtitles, the reaction lane, the skip
  /// button, the up-next prompt and the info overlay, none of which read it.
  /// Only the `Transform.scale` around the video does.
  final ValueNotifier<double> _videoZoom = ValueNotifier<double>(1.0);

  /// The zoom the current pinch started from, so a gesture scales relative to
  /// where it began rather than snapping back to 1.0 on every touch.
  double _zoomAtPinchStart = 1.0;

  /// Whether the live readout is on screen. Session-only on purpose: it is a
  /// diagnostic, and nobody wants to find it still there next week.
  bool _showPlayerInfo = false;

  /// Whether the automatic translation attempt has been made for the episode
  /// on screen. Per episode, not per session — reset in _resetForEpisode.
  bool _autoTranslateDone = false;

  /// Which rows the info overlay may show. Read once at open and updated when
  /// the picker changes it, rather than re-read on every frame — the overlay
  /// rebuilds on every position tick and a Hive read there is pure waste.
  Set<String> _infoFields = PlayerInfoFields.fromStored(
    getIt<HiveService>().getPlayerInfoFields(),
  );

  /// The viewer's bar arrangement. Read once at open: it can only change from
  /// the editor, and returning from that re-reads it.
  PlayerControlsLayout _layout = PlayerControlsLayout.fromStored(
    getIt<HiveService>().getPlayerControlsLayout(),
  );

  String? _errorMessage;

  /// The failure as the engine reported it, before translation.
  ///
  /// [_errorMessage] is what the viewer reads — a `PlaybackFaultKind` sentence
  /// or a humanised line — and by then the words the classifiers key on are
  /// gone. `isCloudflareError(_errorMessage)` therefore never matched anything
  /// and the "Solve Cloudflare" button on the error screen was unreachable
  /// code: the one screen where a challenge is visible to the viewer was the
  /// one screen that could not offer to solve it.
  String? _errorRaw;

  /// Where the episode is outside the app, when that is all its source had.
  /// Counts only while [_errorRaw] is still its message.
  ExternalLinksException? _externalLinks;

  /// Whether the error on screen moves to another source by itself, worked
  /// out once per error (see `_failoverOffered`).
  String? _failoverKey;
  bool _failoverOffer = false;
  bool _isCodecError = false;
  bool _initializing = true;
  _LoadingStage _stage = _LoadingStage.loading;

  /// Set for the duration of a deliberate server change, so the loading
  /// overlay can name the mirror being switched to instead of showing the
  /// same spinner somebody was trying to escape. Cleared once the new stream
  /// is playing (or has failed).
  ServerSwitch? _serverSwitch;

  /// Which episodes are loaded and which one is playing.
  ///
  /// THE SEAM. These were three loose fields — `_episodes`, `_windowStart`,
  /// `_episodeIndex` — with the rule connecting them written in a comment and
  /// enforced by nothing. The rule is in [EpisodeWindow] now, where it is
  /// testable without a widget tree, and the sixteen tests that came with it
  /// pin the case this player got wrong for a year: Next greyed out at episode
  /// 100 of 1176, because the test asked whether the next episode was LOADED
  /// rather than whether it EXISTS.
  ///
  /// Everything below is a forwarding getter, so the hundred-odd readers
  /// spread across fifteen part files did not have to change. They can move to
  /// `_window` one at a time, or never — what matters is that there is one
  /// place left that can answer these questions wrongly.
  late EpisodeWindow _window = EpisodeWindow(
    episodes: List.of(widget.args.episodes),
    windowStart: widget.args.windowStart,
    index: 0,
    total: widget.args.effectiveTotal,
    isSerial: widget.args.isSerial,
  );

  List<EpisodeEntity> get _episodes => _window.episodes;
  int get _windowStart => _window.windowStart;
  int get _episodeIndex => _window.index;
  // Kept even though nothing reads it today: it is the question the greyed-out
  // Next button got wrong, and the next reader looking for "which episode of
  // how many" should find it here rather than adding the sum back by hand.
  // ignore: unused_element
  int get _absoluteIndex => _window.absoluteIndex;
  bool get _hasNextEpisode => _window.hasNext;
  bool get _hasPrevEpisode => _window.hasPrev;
  bool _controlsVisible = true;
  bool _locked = false;

  /// Whether the controls are the phone's own glass buttons (iOS 26+),
  /// decided once on the first build so Flutter and UIKit never swap under
  /// the viewer — again only when Reduce Transparency is thrown.
  bool _nativeControls = false;
  bool? _nativeDecidedUnder;

  /// Settings → Player → Controls style, read once as the page opens.
  late final PlayerControlsStyle _controlsStyle = _hive.playerControlsStyle;

  /// Added and removed as listeners through these, never by method name: the
  /// methods live in extensions, whose tear-offs are a new closure each time,
  /// and `removeListener` would match none of them.
  late final VoidCallback _majorChange = _onMajorChange;
  late final VoidCallback _seekRefusal = _onSeekRefused;
  late final VoidCallback _castChange = _onCastChange;
  late final VoidCallback _partyChange = _onPartyStateChanged;
  late final VoidCallback _windowChange = _onWindowFullscreen;
  late final Future<void> Function() _closeSave = _saveBeforeClose;

  /// The small players draw no native bars: the corner player is moved and
  /// clipped as a whole, which a hosted view cannot follow.
  bool get _nativeBars => _nativeControls && !_compact;
  _SidePanel _panel = _SidePanel.none;

  String? _currentLang;
  List<String> _serverLangs = const [];

  List<SubtitleEntity> _subtitles = const [];

  /// Owned by the page, not a singleton.
  ///
  /// A cast session belongs to the thing being watched. Leaving one alive after
  /// the player closes would keep a television playing an episode the app has
  /// forgotten, with no screen left that can stop it.
  final CastController _cast = CastController();
  int _activeSubtitleIndex = -1;

  /// What the C key switched off, to switch on again: a row of [_subtitles] or
  /// the id of a track in the stream.
  int? _offSubtitleIndex;
  String? _offSubtitleTrack;

  /// Cues for the active track, already sorted by start time — see
  /// [_PlayerSubtitles._loadSubtitle]. Null means "no track loaded".
  List<Caption>? _captionFile;

  /// A second subtitle track, shown above the first.
  ///
  /// For watching in a language you are learning: the original underneath, your
  /// own language above it, both timed to the same frame. Sharing one track
  /// cannot do this — the two are separate files with separate timings, and
  /// switching between them loses the line you were reading.
  List<Caption>? _secondaryCaptionFile;
  int _secondarySubtitleIndex = -1;
  // AI-translated tracks build their cues progressively and hold them here,
  // keyed by the entity's 'ai:<n>' marker, so re-selecting one restores the
  // cues instead of trying to download an empty url.
  final Map<String, List<Caption>> _aiCaptions = {};

  /// Goes up when another episode takes the place of this one's subtitles:
  /// what was still on its way for the last is not for this one.
  int _subtitleRound = 0;
  int _aiTrackCounter = 0;
  final ValueNotifier<int> _subtitleOffsetMs = ValueNotifier<int>(0);

  /// Frame-rate conversion factor for the active subtitle. A 25fps subtitle
  /// played over 23.976fps content drifts ~4.3%, which a constant offset cannot
  /// correct; the lookup divides by this. 1.0 means no conversion.
  final ValueNotifier<double> _subtitleRate = ValueNotifier<double>(1.0);
  SubtitleStyle _subtitleStyle = SubtitleStyle.defaults();

  String? _thumbnailsKey;
  List<VttThumbnail> _vttThumbnails = const [];

  /// Where [vttCueIndexAt] last found a cue, so the next scrub sample starts
  /// its search there instead of at the top of a 1440-entry list.
  int _lastVttIndex = -1;
  ThumbnailsEntity? _storyboard;

  /// What the source's thumbnails are fetched with: the sprite sheets sit on
  /// the same header-gated hosts as the VTT that lists them.
  Map<String, String> _thumbnailHeaders = const {};

  /// A sprite sheet would not load. The seek preview then decodes frames
  /// itself, as it does for a source with no thumbnails at all.
  bool _thumbnailsFailed = false;
  final ValueNotifier<double?> _sliderDragValue = ValueNotifier<double?>(null);

  /// Seeded from Settings → Player in [initState]; still freely changed
  /// mid-playback from the speed sheet, which does not write the default back.
  final TitlePrefsStore _titlePrefs = TitlePrefsStore();
  final WatchStatsStore _watchStats = WatchStatsStore();

  /// Seconds already added to the totals, so a tick banks only the new stretch.
  /// Banking, the 85% mark and the once-per-episode tracker ledger.
  ///
  /// These were `_bankedSeconds`, `_trackersReported` and a threshold constant,
  /// each with a comment explaining a rule that nothing enforced. See
  /// [WatchProgress].
  final WatchProgress _progress = WatchProgress();

  /// Whether this episode has already been counted as finished. Reset when the
  /// player moves to another episode.
  bool _countedComplete = false;

  /// Whether this episode's last two seconds have already been handled.
  ///
  /// The listener that notices the end fires on every position tick, so
  /// without this the end-of-episode bookkeeping ran a dozen times in a row.
  /// Reset alongside [_countedComplete].
  bool _endHandled = false;

  /// This episode was reached by auto-advance rather than by being opened.
  ///
  /// Read only by the "start paused" preference, which is about the app
  /// starting a stream on its own when a page is opened — not about refusing
  /// to continue a run somebody is already watching. Never reset: once a
  /// session has advanced, everything after it in that session is a
  /// continuation.
  bool _autoAdvanced = false;

  double _playbackSpeed = 1.0;

  /// The picture profile in force. Read from settings at open and changeable
  /// from the player, because the reason to change it — the room got dark — is
  /// something that happens mid-episode.
  ColorProfile _colorProfile = ColorProfile.natural;

  /// The Anime4K chain in force, and where its files live.
  ShaderPreset _shaderPreset = ShaderPreset.off;
  ShaderTier _shaderTier = ShaderTier.mid;
  final ShaderStore _shaders = ShaderStore();
  _PlayerFit _fit = _PlayerFit.contain;
  bool _isPortrait = false;

  /// Whether this page currently holds the screen-awake lock. See
  /// _syncWakelock: it follows playback, not the page's lifetime.
  bool _wakelockHeld = false;
  bool _isFullscreen = false;
  double _volumeBeforeMute = 1.0;

  double _brightness = 0.5;
  double _volume = 1.0;

  /// What the player's own volume knob is set to in order to make up the part
  /// of [_volume] the system could not take, 1.0 when there is nothing to make
  /// up. See [systemVolumeGain].
  double _volumeGain = 1.0;

  /// Swipe levels not yet handed to the system, and the timer pacing them.
  /// See _pushSystemLevels in player_page.pip.dart.
  bool _brightnessDirty = false;
  bool _volumeDirty = false;

  /// A swipe's starting level is being read; see _rebaseSwipeLevel.
  bool _swipeLevelReady = true;
  int _swipeToken = 0;
  Timer? _systemLevelTimer;
  final ValueNotifier<_SwipeIndicator?> _swipeIndicator =
      ValueNotifier<_SwipeIndicator?>(null);

  Offset? _dragStart;
  bool? _dragIsHorizontal;
  _SwipeType? _dragSwipeType;

  final ValueNotifier<_ScrubState?> _scrub = ValueNotifier<_ScrubState?>(null);

  /// A finger is on the seek bar. Apart from the drag value, which is held
  /// until the seek lands to keep the thumb still: the preview card went
  /// with that value and hung on for up to a second after the finger lifted.
  final ValueNotifier<bool> _seekBarDragging = ValueNotifier<bool>(false);

  /// Where the finger first touched the video, before any recogniser had
  /// decided what the touch was: the swipe measures from here, not from where
  /// it was recognised, so the first centimetre of travel is not lost.
  Offset? _pointerDownAt;

  /// The system took the touch away (a gesture from the edge, a call). The
  /// scale recogniser reports that as an ordinary end, which committed the
  /// swipe's seek; this turns it back into a cancel.
  bool _pointerCancelled = false;

  /// A pinch has ended with a finger still down. That finger is ignored until
  /// it lifts, so the tail of a pinch cannot start a scrub.
  bool _pinchLatched = false;
  final ValueNotifier<bool> _speedBoost = ValueNotifier<bool>(false);
  double? _speedBeforeBoost;

  /// The seek row exactly as the last visible build left it, handed straight
  /// back while the overlay is faded out so the engine's ticks stop rebuilding
  /// a row nobody can see. Cleared by nothing: every visible build replaces it.
  Widget? _restingSeekRow;

  Timer? _hideTimer;
  Timer? _historyTimer;

  /// The last history write, for a window that is closing to wait on.
  Future<void>? _historyWrite;
  late final AnimationController _controlsAnimation;

  final _EpisodeSocial _social = _EpisodeSocial();

  late final AnimationController _seekRippleController;
  Timer? _seekRippleTimer;

  /// The ±10 s pill: which way the last double tap went and how much the
  /// burst has added up to, with a direction of 0 meaning no pill on screen.
  ///
  /// A notifier for the same reason as [_videoZoom]: `_showSeekRipple` fired
  /// two `setState` calls per double tap, each rebuilding the whole player
  /// Stack, and nothing outside the pill reads either number.
  final ValueNotifier<({int dir, int secs})> _seekRipple =
      ValueNotifier<({int dir, int secs})>((dir: 0, secs: 0));

  int _retryAttempts = 0;

  /// Hard ceiling on auto-retries for the current episode. [_retryAttempts] is
  /// reset every time the controller reports `isInitialized`, so on a source that
  /// initializes and *then* errors (common for CloudStream links that expire or
  /// 403 mid-playback) it alone would let the retry loop run forever. This one is
  /// only cleared on a genuine fresh start (new episode / quality switch).
  int _lifetimeRetries = 0;

  bool _autoRetrying = false;

  final ChannelRetries _channel = ChannelRetries();

  /// Mid-stream network drops re-opened in place, and [_playbackWatch]'s
  /// reading at the last one. See `_reconnectInPlace`.
  int _networkReconnects = 0;
  Duration _networkReconnectWatch = Duration.zero;

  /// The last position the stream reported while playing cleanly, or the
  /// viewer seeked to. ExoPlayer replaces its whole value on an error (position
  /// 0:00), so a retry that read the controller restarted the episode from the
  /// beginning.
  Duration _lastPlayedPosition = Duration.zero;

  /// How long what is playing was when the engine last said.
  Duration _knownDuration = Duration.zero;

  /// The viewer went back to 0:00 by hand, so history may say 0:00.
  bool _startedOver = false;

  /// The host moved a party on to something this page has no episode for.
  bool _partyElsewhere = false;

  /// Stream hosts already asked whether a Cloudflare challenge is what made
  /// them refuse — once each per player, since the answer costs a request.
  final Set<String> _cfChecked = {};

  /// Hosts whose challenge was solved here. Their clearance was earned with
  /// [kSozoUserAgent], and Cloudflare honours it only alongside that agent.
  final Set<String> _cfSolved = {};

  /// The stream behind a challenge that could not be solved headlessly — what
  /// the error screen's "Solve Cloudflare" opens for someone to answer.
  Uri? _cfWall;
  final Stopwatch _playbackWatch = Stopwatch();
  bool _streakPingScheduled = false;

  /// Episode numbers already reported to AniList in this session.
  ///
  /// The progress check runs on every position tick, and auto-play means one
  /// player instance can cover several episodes — a plain bool would report the
  /// first episode and nothing after it.

  bool _wasPlaying = false;
  bool _wasBuffering = false;
  bool _wasInitialized = false;
  String? _lastError;

  // --- Watch2Gether (see player_page.party.dart). Fields must live here
  // because Dart extensions cannot declare instance fields.
  bool _applyingRemote = false;
  Timer? _partyHeartbeat;
  Timer? _partyDrift;
  PartyPlayback? _lastPartyPlayback;
  StreamSubscription<PartyPlayback>? _partySyncSub;
  StreamSubscription<PartyContent>? _partyContentSub;
  bool _partyControlSnapshot = false;
  // True while the sync binding (timers + stream subs) is live. Lets the player
  // activate the binding when a party is created/joined WHILE it is already open.
  bool _partyBindingActive = false;
  // Set when a party:content identity cannot be resolved on THIS device because
  // the required on-device plugin/extension is missing. Renders the actionable
  // install view in place of the generic error overlay.
  PartyResolveCapability? _pluginRequired;

  // --- Android TV / D-pad (see player_page.tv.dart). Dart extensions cannot
  // declare instance fields, so the remote's focus and step-seek state lives
  // here. All of it is inert unless isTvPlatform is true.
  //
  // _tvRootFocus is an ancestor of every control, so it sees each key before
  // the app-level directional-traversal shortcut and decides, per keystroke,
  // whether the D-pad drives playback or moves focus. It is a *scope* on
  // purpose: when a focused control is unmounted (controls auto-hide, the
  // buffering spinner replaces the play cluster) focus falls back to the
  // nearest enclosing scope. If that were the route's scope instead of this
  // node, it would no longer be in the key-event chain and the remote would go
  // dead until the next tap.
  final FocusScopeNode _tvRootFocus = FocusScopeNode(
    debugLabel: 'tvPlayerRoot',
  );

  /// Focus scope for the TV side panel (quality / episodes).
  ///
  /// The panel is drawn INSIDE the player's own focus scope, so opening it did
  /// not move focus: the rows' `autofocus` only wins when nothing in the
  /// enclosing scope holds focus, and the player controls always do. The panel
  /// therefore appeared while the remote kept driving the controls behind it —
  /// which is what "quality doesn't work on TV" actually was. Giving the panel
  /// its own scope lets [_openPanel] hand focus over and [_closePanel] hand it
  /// back deterministically.
  final FocusScopeNode _tvPanelFocus = FocusScopeNode(
    debugLabel: 'tvPlayerPanel',
  );
  final FocusNode _tvPlayFocus = FocusNode(debugLabel: 'tvPlayerPlay');
  final FocusNode _tvStopSwitchFocus = FocusNode(debugLabel: 'tvStopSwitch');
  final FocusNode _tvSeekFocus = FocusNode(debugLabel: 'tvPlayerSeek');

  /// Debounce that turns a burst of left/right presses into a single seek.
  Timer? _tvSeekCommit;
  DateTime? _tvSeekLastStep;
  int _tvSeekRepeats = 0;

  /// Side-panel scroll controller, recreated per open so the episode list can
  /// start near the episode being watched instead of at the top.
  ScrollController? _tvPanelScroll;

  /// Latched by [_exit] on TV so the intercepting [PopScope] lets the very next
  /// pop through. Without it the deliberate exit would be swallowed by the same
  /// guard that protects against accidental BACK.
  bool _tvPopAllowed = false;

  /// Monotonic time for the tap, lock and end-of-stream state machines.
  final Stopwatch _clock = Stopwatch()..start();
  Duration get _now => _clock.elapsed;

  final TapSeekTracker _tapSeek = TapSeekTracker();
  Timer? _tapTimer;

  final LockPill _lockPill = LockPill();
  Timer? _lockPillTimer;

  final EndOfStreamDetector _endOfStream = EndOfStreamDetector();
  Timer? _endWatch;

  /// mpv Auto: stalls counted for a step down, and the `hls-bitrate` in force
  /// after one (null = the start choice). [_autoBitrateBefore] is for Undo.
  final StallWatchdog _stallWatch = StallWatchdog();
  final FrozenWatch _frozen = FrozenWatch();
  String? _autoBitrate;
  String? _autoBitrateBefore;

  /// Desktop: whether this computer keeps up, and what was done about it.
  final FrameDropWatch _frameDrops = FrameDropWatch();
  final Set<PcRelief> _reliefs = {};

  /// Desktop: the stream the remembered sound language was asked of.
  PlayerController? _audioAppliedFor;
  bool _resumeNoted = !isDesktopPlatform;
  int _endTicks = 0;

  /// "Try with the mpv engine" after a codec fault on the native engine. For
  /// this player only; the engine setting is untouched.
  bool _mpvForSession = false;

  /// mpv failed mid-playback once and was reopened with `hwdec=no`.
  bool _mpvSoftwareRetried = false;

  /// The orientation was turned to portrait for a vertical clip, so a
  /// landscape episode after it turns it back.
  bool _autoPortrait = false;
  PlayerController? _orientedFor;

  /// Desktop: the level and mute, on their own so a turn of the wheel redraws
  /// the volume control and not the page.
  final ValueNotifier<DesktopVolume> _desktopVolumeNote = ValueNotifier(
    const DesktopVolume(),
  );
  DesktopVolume get _desktopVolume => _desktopVolumeNote.value;
  Timer? _volumeSave;
  Timer? _volumeNoteTimer;

  /// Desktop mouse, see player_page.desktop.dart.
  late final ControlsIdle _idle = ControlsIdle(
    isPlaying: () => mounted && (_controller?.value.isPlaying ?? false),
    mayHide: () => mounted && _mayHideControls(),
    hide: () => _hideControlsNow(),
  );
  bool _pointerOnControls = false;

  /// A file or share dialog of our own is up: losing the focus to it is not
  /// leaving for another app.
  bool _systemDialogOpen = false;
  bool _menuOpen = false;
  final GlobalKey<DesktopPlayerMenuState> _menuKey = GlobalKey();

  final ValueNotifier<_PlayerToast?> _toastNote = ValueNotifier(null);
  Timer? _toastTimer;
  bool _errorDetailsOpen = false;

  final FocusNode _tvUpNextFocus = FocusNode(debugLabel: 'tvUpNext');
  bool _upNextShown = false;

  @override
  void initState() {
    super.initState();
    // Brought up alongside playback rather than at app start: on desktop it
    // opens a socket to the Discord client, and there is no reason to hold one
    // while somebody is browsing. Failure is silent and expected — Discord
    // simply may not be running.
    if (_hive.discordPresenceEnabled) {
      unawaited(getIt<DiscordPresenceService>().start());
    }
    _subtitleStyle = _hive.getSubtitleStyle();
    _playbackSpeed =
        _titlePrefs.speedFor(
          widget.args.provider,
          widget.args.contentUrl ?? '',
        ) ??
        _hive.getDefaultPlaybackSpeed();
    _colorProfile = ColorProfile.fromId(_hive.getColorProfile());
    _shaderPreset = ShaderPreset.fromId(_hive.getShaderPreset());
    _shaderTier = ShaderTier.fromId(_hive.getShaderTier());
    _fit = _playerFitFromId(_hive.getDefaultPlayerFit());
    _seekSeconds = _hive.getDoubleTapSeekSeconds();
    _longPressBoost = _hive.getLongPressBoost();
    _brightnessGestureEnabled = _hive.brightnessGestureEnabled;
    _volumeGestureEnabled = _hive.volumeGestureEnabled;
    _autoPipSetting = _hive.autoPipEnabled;
    if (isDesktopPlatform) {
      final stored = _hive.getDesktopVolume();
      _desktopVolumeNote.value = DesktopVolume.restore(
        stored.level,
        stored.muted,
      );
      _volume = _desktopVolume.applied;
      DesktopWindow.fullscreen.addListener(_windowChange);
      DesktopWindow.addBeforeClose(_closeSave);
    }
    _endWatch = Timer.periodic(const Duration(seconds: 1), (_) {
      if (isDesktopPlatform && ++_endTicks % 5 == 0) {
        unawaited(_checkFrameDrops());
      }
      if (!_checkEnd()) _checkFrozen();
    });
    _window = _window.at(
      widget.args.initialEpisodeIndex.clamp(
        0,
        _episodes.isEmpty ? 0 : _episodes.length - 1,
      ),
    );
    // Per-title first, global second. Somebody who watches one show dubbed and
    // the next subbed had a single setting fighting them on every episode; the
    // show they are actually opening now decides, and the global value is only
    // the default for a title nothing is remembered about.
    _currentLang =
        widget.args.initialLang ??
        _titlePrefs.langFor(
          widget.args.provider,
          widget.args.contentUrl ?? '',
        ) ??
        _hive.getPreferredMediaLang();
    _restoreSubtitleSync();
    _controlsAnimation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1,
    );
    _seekRippleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    WidgetsBinding.instance.addObserver(this);
    _lockGate.addListener(_resumeOnceUnlocked);
    PlayerDock.popups.addListener(_onPopup);
    _pipChannel.setMethodCallHandler(_onPipMethodCall);
    if (isIosPlatform) _iosPipChannel.setMethodCallHandler(_onIosPipCall);
    _attachPlayerSystem();
    unawaited(_loadSystemControlValues());
    PlayerLog.instance
      ..clear()
      ..clearContext()
      ..setContext({
        'provider': widget.args.provider,
        'title': widget.args.title,
        'serial': widget.args.isSerial.toString(),
      });
    unawaited(PlayerLog.instance.init());
    if (isTvPlatform) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _tvRootFocus.requestFocus();
      });
    }
    _partyInit();
    _startup();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (c == null) return;
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        // Leaving ends a held finger with no gesture callback at all, so a
        // hold-to-boost left on comes back at 2x. See [_releaseSpeedBoost].
        _releaseSpeedBoost();
        // Inactive is another app in front. Hidden is Cmd-H or the window
        // gone entirely, where a floating player is the one thing not wanted.
        if (isDesktopPlatform && state == AppLifecycleState.inactive) {
          unawaited(_floatWhenLeaving());
        }
        final leaving = pausesOnLifecycle(
          state,
          desktop: isDesktopPlatform,
          // A phone's corner player is not over the other apps: it stops
          // with the app it is in.
          inPip: (_isPip && !_phoneDocked) || _pipTracker.active,
        );
        if (leaving && c.value.isInitialized && c.value.isPlaying) {
          _resumeAfterPause = true;
          c.pause();
        }
        if (leaving) _handBackBrightness();
        if (_iosPipUp && state != AppLifecycleState.inactive) {
          _leftUnderIosPip = true;
        }
        // Backgrounded is the last callback Android reliably delivers before
        // it is free to kill the process, and `dispose` is not delivered at
        // all when it does. Keeping playing in PiP or on the desktop does not
        // reach the pause above either, so the flush is unconditional: at
        // worst it rewrites a row the tick just wrote.
        _saveHistory();
        break;
      case AppLifecycleState.resumed:
        if (isIosPlatform) unawaited(getIt<LocalHlsProxy>().wake());
        // Back from Android's or iOS's floating window. On the desktop
        // "resumed" only means the window got focus back — a click on the
        // always-on-top mini window, or on the app around the corner player —
        // and clearing _isPip there drew the full control bar into a 426-px
        // window, under and over the mini controls.
        _pipTracker.onResumed();
        if (_iosPipUp) {
          // The iPhone's window outlives the return to the app, and playing
          // here under it would be two sounds at once. Only back from the
          // background: the notification shade also ends in "resumed".
          if (_leftUnderIosPip) unawaited(_takeBackIosPip());
        } else if (_isPip && !_compact && mounted) {
          setState(() => _isPip = false);
        }
        if (!_phoneDocked) _reapplyBrightness();
        _resumeOnceUnlocked();
        break;
      case AppLifecycleState.detached:
        // The engine is going away and dispose may never run. Last chance.
        _saveHistory();
        break;
    }
  }

  /// The native bars leave the picture while a sheet is over them, and what
  /// Flutter draws of the controls goes and comes back with them.
  void _onPopup() {
    if (!mounted || !_nativeBars || !_controlsVisible) return;
    if (PlayerDock.popups.value) {
      _controlsAnimation.reverse();
    } else {
      _controlsAnimation.forward();
    }
  }

  /// Plays [c] without a press, if this is a moment for it.
  Future<void> _playWhenSeen(PlayerController c) async {
    switch (unaskedPlay(
      WidgetsBinding.instance.lifecycleState,
      desktop: isDesktopPlatform,
      inPip: (_isPip && !_phoneDocked) || _pipTracker.active,
      locked: isMobilePlatform && _lockGate.isLocked,
      elsewhere: _iosPipUp || _cast.isCasting,
    )) {
      case UnaskedPlay.now:
        await c.play();
      case UnaskedPlay.onReturn:
        _resumeAfterPause = true;
      case UnaskedPlay.never:
    }
  }

  /// Plays on after the background, but never behind the PIN pad.
  void _resumeOnceUnlocked() {
    if (!_resumeAfterPause || isMobilePlatform && _lockGate.isLocked) return;
    _resumeAfterPause = false;
    final c = _controller;
    if (c != null && c.value.isInitialized) c.play();
  }

  void _plog(String message, {LogLevel level = LogLevel.info}) =>
      PlayerLog.instance.add(message, level: level);

  @override
  void dispose() {
    _previewWarm?.cancel();
    // Leaving the player from the mini window must not leave the app a
    // thumbnail above everything else.
    if (_desktopMini) unawaited(DesktopWindow.exitMini());
    // Closed from the corner, or disposed some other way while there: the
    // dock must not keep pointing at a page that no longer exists.
    final pageKey = widget.key;
    if (pageKey is GlobalKey) PlayerDock.instance.forget(pageKey);
    if (isDesktopPlatform) {
      DesktopWindow.fullscreen.removeListener(_windowChange);
      DesktopWindow.removeBeforeClose(_closeSave);
      unawaited(DesktopWindow.setPinned(false));
    }
    SoloSound.release(this);
    _lockGate.removeListener(_resumeOnceUnlocked);
    PlayerDock.popups.removeListener(_onPopup);
    _keyFocus.dispose();
    _miniHover.dispose();
    // Leaving mid-play is a pause as far as Trakt's "watching now" goes.
    if (_traktPlaying) _syncTraktScrobble(false);
    _mediaGeneration++;
    // Discord first, and unconditionally.
    //
    // Leaving a profile saying somebody is watching a film they closed an hour
    // ago is the one failure of this feature that other people can see, so it
    // is cleared before anything below is allowed to throw. Cheap when
    // presence was never switched on: the service is inert until started.
    if (_hive.discordPresenceEnabled) {
      final discord = getIt<DiscordPresenceService>();
      discord.update(null);
      unawaited(discord.stop());
    }

    // A television left playing an episode the app has forgotten has no screen
    // left that can stop it, so the session goes before anything else can throw
    // and skip this.
    _cast.removeListener(_castChange);
    unawaited(_castPlace?.cancel());
    _cast.dispose();
    // Then stop seeding. Fire-and-forget because dispose cannot await, and the
    // request is a localhost round trip that completes long before the process
    // would care.
    final torrentHash = _torrentHash;
    if (torrentHash != null) {
      _torrentEngine.drop(torrentHash).whenComplete(_torrentEngine.dispose);
      _torrentHash = null;
    } else {
      _torrentEngine.dispose();
    }
    _jellyfinStop();
    // The screens below hear of it once this frame is done: the tree is locked
    // while a page is being torn down.
    final history = _history;
    WidgetsBinding.instance.addPostFrameCallback((_) => history.flushQuiet());
    _saveHistory(flush: false);
    _schedulePruneAfterPlayback();
    // Push the position the viewer just stopped at, so another device can pick
    // it up. Without this the progress only leaves the phone the next time the
    // History screen happens to be opened.
    getIt<HistorySyncService>().sync();
    _partyDispose();
    WidgetsBinding.instance.removeObserver(this);
    _pipChannel.setMethodCallHandler(null);
    _detachPlayerSystem();
    if (isIosPlatform) {
      _iosPipChannel.setMethodCallHandler(null);
      // Leaving the player while the floating window is up: it goes too.
      if (_isPip) unawaited(_iosPipChannel.invokeMethod('stop'));
    }
    _sleepTicker?.cancel();
    _hideTimer?.cancel();
    _idle.cancel();
    _volumeNoteTimer?.cancel();
    _saveVolumeNow();
    _desktopVolumeNote.dispose();
    _historyTimer?.cancel();
    _seekRippleTimer?.cancel();
    _tapTimer?.cancel();
    _lockPillTimer?.cancel();
    _endWatch?.cancel();
    _toastTimer?.cancel();
    _toastNote.dispose();
    _tvUpNextFocus.dispose();
    PlayerController.mpvHwdec = null;
    _systemLevelTimer?.cancel();
    _tvSeekCommit?.cancel();
    _tvRootFocus.dispose();
    _tvPanelFocus.dispose();
    _tvPlayFocus.dispose();
    _tvStopSwitchFocus.dispose();
    _tvSeekFocus.dispose();
    _tvPanelScroll?.dispose();
    _controlsAnimation.dispose();
    _social.dispose();
    _seekRippleController.dispose();
    _scrub.dispose();
    _seekBarDragging.dispose();
    _speedBoost.dispose();
    _swipeIndicator.dispose();
    _sliderDragValue.dispose();
    _videoZoom.dispose();
    _seekRipple.dispose();
    _subtitleOffsetMs.dispose();
    _subtitleRate.dispose();
    final c = _controller;
    if (c != null) {
      c.removeListener(_majorChange);
      c.seekRefused.removeListener(_seekRefusal);
      try {
        c.pause();
      } catch (_) {}
      c.dispose();
    }
    _controller = null;
    FramePreviewService.close();
    _restoreSystemUi();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final rt = GlassSense.reduceTransparencyOf(context);
    if (_nativeDecidedUnder != rt) {
      _nativeDecidedUnder = rt;
      _nativeControls = NativeControls.decide(context, chosen: _controlsStyle);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_docked) _reportDockAspect();
    return PopScope(
      // BACK is the *only* dismiss affordance on a remote, so on TV the player
      // intercepts it and unwinds one layer at a time (panel -> pending scrub ->
      // controls -> exit) rather than dumping the viewer out mid-episode.
      // _exit() latches _tvPopAllowed when the exit is genuinely intended.
      // Phone and desktop keep the unconditional pop they ship today.
      // Locked, a phone's BACK only brings the unlock pill back.
      canPop: (!isTvPlatform && !_locked) || _tvPopAllowed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _locked && !isTvPlatform) {
          _showLockPill();
          return;
        }
        if (didPop || !isTvPlatform) {
          // Docking pops the route too, but the page plays on in the corner:
          // its wakelock and window state are still in use.
          if (_docked) return;
          _restoreSystemUi();
          return;
        }
        _onTvBack();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: _wrapPlayerShortcuts(
          Scaffold(
            backgroundColor: Colors.black,
            body: LayoutBuilder(
              builder: (context, constraints) => _wrapMouse(
                GestureDetector(
                  // ANCESTOR of the whole Stack, deliberately, and it has to stay
                  // that way.
                  //
                  // It was briefly moved to a Positioned.fill sibling below the
                  // controls, to stop its long-press recogniser competing with the
                  // seek bar's drag. That broke two things and fixed nothing worth
                  // the trade. Measured, not guessed:
                  //
                  //  * The controls scrim is a full-screen DecoratedBox, and a
                  //    RenderDecoratedBox DOES take the hit — a hit-test at the
                  //    centre of the screen stops there and never reaches a sibling
                  //    below it. So every gesture died the moment the controls
                  //    became visible, which is exactly how it was reported.
                  //  * The error card, the missing-plugin view and the loading
                  //    overlay all live in the Stack's first child, so an opaque
                  //    sibling above them swallowed Try again, Alternate sources
                  //    and View logs.
                  //  * And the conflict it was meant to fix does not cancel the
                  //    drag at all: holding the thumb past the long-press timeout
                  //    still delivers onChangeEnd. It only fires a spurious 2x
                  //    speed boost, which _absorbAncestorGestures now stops at the
                  //    seek bar itself.
                  //
                  // As an ancestor these recognisers are in the hit-test path for
                  // every touch, whatever is drawn on top.
                  behavior: HitTestBehavior.opaque,
                  // On the desktop the mouse has its own layer around this one
                  // (_wrapMouse): a double-tap recogniser here held every
                  // button in the player back by 300 ms, and the scale one
                  // took any click that slipped 2 px for a scrub.
                  supportedDevices: isDesktopPlatform ? _kFingerDevices : null,
                  // Touch screens resolve taps themselves (_onVideoTap), so a
                  // single tap waits only when a double tap could follow.
                  onTap: isDesktopPlatform || _tapTap || _phoneDocked
                      ? null
                      : _locked
                      ? _showLockPill
                      : _compact
                      ? _togglePlay
                      : _toggleControls,
                  onTapUp: _tapTap
                      ? (d) => _locked
                            ? _showLockPill()
                            : _onVideoTap(d.localPosition, constraints)
                      : null,
                  onDoubleTap:
                      isDesktopPlatform || _locked || _tapTap || _phoneDocked
                      ? null
                      : _docked
                      ? _expandFromDock
                      : _desktopMini
                      ? _toggleDesktopMini
                      : _toggleFullscreen,
                  // Scale, not pan: Flutter asserts if both are registered, since
                  // scale is a superset. One finger is routed straight back into
                  // the old pan handlers — see _onScaleUpdate — so brightness,
                  // volume and swipe-seek behave exactly as before, and two
                  // fingers pinch-zoom the picture.
                  // In the mini window a drag moves the window instead, and
                  // in the corner player it moves the corner player.
                  onScaleStart: _locked || _compact
                      ? null
                      : (d) => _onScaleStart(d, constraints),
                  onScaleUpdate: _locked || _compact
                      ? null
                      : (d) => _onScaleUpdate(d, constraints),
                  onScaleEnd: _locked || _compact ? null : _onScaleEnd,
                  // Off while the controls are up, and not merely because the
                  // boost refuses to engage then (_onLongPressStart returns on
                  // _controlsVisible): a registered LongPressGestureRecognizer
                  // wins the arena unconditionally at its 500 ms deadline,
                  // while the seek bar's own HorizontalDragGestureRecognizer
                  // only accepts once the finger has travelled kTouchSlop. So
                  // a viewer who rests a finger on the bar to read the scrub
                  // preview before dragging had the drag cancelled under them,
                  // and Slider wires onCancel to _endInteraction — which fires
                  // onChangeEnd with the touch-DOWN value, committing a seek to
                  // the press point and leaving the bar dead for the rest of
                  // the gesture. Leaving the arena empty here is what lets the
                  // Slider keep the pointer; an empty long press declared
                  // around the bar instead would win it just the same.
                  onLongPressStart: _locked || _compact || _controlsVisible
                      ? null
                      : _onLongPressStart,
                  onLongPressEnd: _locked || _compact || _controlsVisible
                      ? null
                      : _onLongPressEnd,
                  child: Listener(
                    // Seen before any recogniser claims the touch, and in the
                    // order they happen: where the finger went down (the
                    // swipe measures from there) and a cancel from the system,
                    // which the scale recogniser would report as an end.
                    onPointerDown: (e) {
                      _pointerDownAt = e.localPosition;
                      _pointerCancelled = false;
                      // The corner player gave the keyboard to the page under
                      // it; a click on the player takes it back.
                      if (_docked && !_phoneDocked && !_keyFocus.hasFocus) {
                        _keyFocus.requestFocus();
                      }
                    },
                    onPointerCancel: (_) {
                      _pointerCancelled = true;
                      // The shade coming down over a held finger ends the hold
                      // without any gesture callback. See [_releaseSpeedBoost].
                      _releaseSpeedBoost();
                    },
                    child: NativeControlsScope(
                      native: _nativeBars,
                      child: PlayerControlsStyleScope(
                        style: _controlsStyle,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _buildVideoLayer(),
                            _buildSubtitleOverlay(),
                            if (!_locked) _buildReactionLane(),
                            if (!_locked) _buildSeekRipple(),
                            if (_locked)
                              _buildLockOverlay()
                            else
                              _buildControlsOverlay(),
                            if (!_locked) _buildScrubOverlay(),
                            if (!_locked) _buildSpeedBoostBadge(),
                            if (!_locked) _buildSwipeIndicator(),
                            // Renders nothing unless the URL is a local torrent stream,
                            // so it is safe to hand it every playback unconditionally.
                            // It keeps showing while the controls are hidden if the
                            // pre-buffer is still filling — that is precisely when the
                            // picture is frozen and the user needs to know why.
                            if (!_phoneDocked)
                              TorrentStatsOverlay(
                                videoUrl: _videoUrl,
                                visible: _controlsVisible && !_locked,
                                top: _isPortrait ? _kPortraitTitleTop + 26 : 62,
                              ),
                            // Above the controls layer so it is reachable while they are
                            // hidden — the offer is at its most useful to a viewer who has
                            // not touched the screen. Renders nothing when no interval is
                            // active, so it costs nothing on non-anime playback.
                            if (!_locked) _buildPlayerInfoOverlay(),
                            if (!_locked) _buildSkipButton(),
                            if (!_locked) _buildUpNextPrompt(),
                            if (!_locked) _buildEpisodeSocialRail(),
                            if (!_locked && _panel != _SidePanel.none)
                              _buildSidePanel(),
                            if (!_locked && _inParty && !_phoneDocked)
                              _buildPartyReactionsLayer(),
                            if (_compact) _buildDesktopMiniOverlay(),
                            if (_iosPipUp)
                              Positioned.fill(child: _buildIosPipCard()),
                            if (!_compact) _buildPlayerToast(),
                            // Last, so it covers everything: while a television is
                            // playing this episode the phone is a remote, and leaving the
                            // local controls reachable underneath would let someone
                            // scrub a surface nobody is watching.
                            _buildCastOverlay(),
                            if (isDesktopPlatform) _buildContextMenu(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _wrapPlayerShortcuts(Widget child) {
    if (isTvPlatform) {
      // Separate handler, not a widened gate: the desktop map consumes all four
      // arrows unconditionally, which on a remote would make directional focus
      // traversal impossible. See player_page.tv.dart.
      // Focus is claimed from initState rather than via autofocus: the error
      // overlay's retry button also autofocuses, and two autofocus requests
      // resolved in one frame within the same scope trip a debug assertion.
      return FocusScope(
        node: _tvRootFocus,
        onKeyEvent: _onTvPlayerKey,
        child: child,
      );
    }
    if (isAndroidPlatform) {
      // A phone or tablet with a hardware keyboard: Space and the arrows.
      return Focus(
        focusNode: _keyFocus,
        // Not in the corner, where the keyboard belongs to the page under it.
        autofocus: !_docked,
        onKeyEvent: (node, event) =>
            node.hasPrimaryFocus &&
                _kAndroidPlayerKeys.contains(event.logicalKey)
            ? _onPlayerKey(node, event)
            : KeyEventResult.ignored,
        child: child,
      );
    }
    if (!isDesktopPlatform) return child;
    return DesktopPlayerKeys(
      focusNode: _keyFocus,
      // Not when the page arrives in the corner: the keyboard stays with the
      // page the viewer went to.
      autofocus: !_docked,
      onKey: _runPlayerKey,
      child: child,
    );
  }

  void _revealControlsForHover() {
    if (_locked || _isPip) return;
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
      _controlsAnimation.forward();
    }
    _scheduleHide();
  }

  KeyEventResult _onPlayerKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    return _runPlayerKey(event.logicalKey, repeat: event is KeyRepeatEvent)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  /// Runs the binding of [k]; false when it has none.
  bool _runPlayerKey(LogicalKeyboardKey k, {required bool repeat}) {
    if (_menuOpen) {
      if (k != LogicalKeyboardKey.escape) return false;
      _menuKey.currentState?.close();
      return true;
    }
    if (_desktopMini && k == LogicalKeyboardKey.escape) {
      _toggleDesktopMini();
      return true;
    }
    if (_docked) {
      // In the corner, Esc hands the keyboard back to the page underneath
      // instead of closing the video — PlayerDockHost takes it from here, as
      // it knows where that page is — and I opens the full player again.
      // Nothing that opens a sheet: there is no room for one.
      if (k == LogicalKeyboardKey.escape) return false;
      if (k == LogicalKeyboardKey.keyI) {
        if (!repeat) _expandFromDock();
        return true;
      }
      if (!_kDockKeys.contains(k)) return false;
    }
    for (final shortcut in _playerShortcuts) {
      if (!shortcut.keys.contains(k)) continue;
      // Swallowed rather than ignored when the party forbids it: the press was
      // aimed at the player, and passing it on would hand a seek to whatever
      // happens to be behind.
      if (shortcut.drivesPlayback && _partyBlockLocal()) return true;
      // Autorepeat is welcome on a seek and fatal almost everywhere else: the
      // key arrives at the OS repeat rate, so a held N walks the season,
      // tearing down and re-resolving a stream per hop, a held S stacks a
      // modal sheet on itself, and a held Esc closes the panel, leaves
      // fullscreen and exits the player in one press. Only the bindings that
      // asked for it repeat; the rest fire once and swallow the rest of the
      // burst.
      if (!shortcut.repeats && repeat) return true;
      shortcut.onKey(k);
      return true;
    }
    return false;
  }

  /// Whether there is a stream to act on yet.
  ///
  /// Every binding that moves the picture goes through a controller that
  /// refuses while nothing is initialized, so during a load those keys are
  /// dead however long the sheet says otherwise.
  bool get _playbackReady => _controller?.value.isInitialized ?? false;

  /// Whether the timeline can be moved at all.
  ///
  /// A broadcast has no timeline to move around in: [_seekRelative] returns
  /// outright while [_isLive], and [_seekTo] accepts nothing but the live
  /// edge. That kills every seek binding — the arrows, J and L, the frame
  /// step, the deciles and Home — and turns End into "go live", which is not
  /// what the line printed beside it says.
  bool get _canSeekByKey => _playbackReady && !_isLive;

  /// Whether the audio-track sheet has anything to show.
  ///
  /// Mirrors [_openAudioTrackSheet]'s own guard, and the common case is that
  /// it does not: most streams carry a single one.
  bool get _hasAudioTrackChoice {
    final c = _controller;
    return c != null && c.supportsAudioTracks && c.audioTracks.length > 1;
  }

  /// Every desktop keyboard binding, in the order the cheat-sheet prints them.
  ///
  /// The handler and the sheet are built from this one list, because the eight
  /// keys that came before were spelled out in an if-chain and written down
  /// nowhere — a shortcut nobody can discover is a shortcut nobody has. A
  /// binding that is not here does not exist; one that is here is live, and is
  /// printed for as long as it can actually do something — see
  /// [_PlayerShortcut.available].
  List<_PlayerShortcut> get _playerShortcuts => [
    _PlayerShortcut(
      keys: const [
        LogicalKeyboardKey.space,
        LogicalKeyboardKey.mediaPlayPause,
        LogicalKeyboardKey.keyK,
      ],
      hint: '${'player.key_space'.tr()}  ·  K',
      label: 'player.shortcut_play_pause'.tr(),
      drivesPlayback: true,
      available: _playbackReady,
      onKey: (_) => _togglePlay(),
    ),
    _PlayerShortcut(
      keys: const [LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowRight],
      hint: '←  /  →',
      label: 'player.shortcut_seek'.tr(args: ['$_seekSeconds']),
      drivesPlayback: true,
      available: _canSeekByKey,
      repeats: true,
      onKey: (k) => _seekByKey(k == LogicalKeyboardKey.arrowRight ? 1 : -1),
    ),
    _PlayerShortcut(
      keys: const [LogicalKeyboardKey.keyJ, LogicalKeyboardKey.keyL],
      hint: 'J  /  L',
      label: 'player.shortcut_seek_long'.tr(
        args: ['${_seekSeconds * _kLongSeekSteps}'],
      ),
      drivesPlayback: true,
      available: _canSeekByKey,
      repeats: true,
      onKey: (k) => _seekByKey(
        k == LogicalKeyboardKey.keyL ? _kLongSeekSteps : -_kLongSeekSteps,
      ),
    ),
    _PlayerShortcut(
      keys: const [LogicalKeyboardKey.comma, LogicalKeyboardKey.period],
      hint: ',  /  .',
      label: 'player.shortcut_frame'.tr(),
      drivesPlayback: true,
      available: _canSeekByKey,
      repeats: true,
      onKey: (k) => _stepFrame(k == LogicalKeyboardKey.period ? 1 : -1),
    ),
    _PlayerShortcut(
      keys: _kDecileKeys,
      hint: '0 – 9',
      label: 'player.shortcut_decile'.tr(),
      drivesPlayback: true,
      available: _canSeekByKey,
      onKey: _seekToDecile,
    ),
    _PlayerShortcut(
      keys: const [LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.arrowDown],
      hint: '↑  /  ↓',
      label: 'player.shortcut_volume'.tr(),
      repeats: true,
      onKey: (k) {
        _setPlayerVolume(
          _volume + (k == LogicalKeyboardKey.arrowUp ? 0.1 : -0.1),
        );
        _showVolumeNote();
      },
    ),
    _PlayerShortcut(
      keys: const [LogicalKeyboardKey.keyM],
      hint: 'M',
      label: 'player.shortcut_mute'.tr(),
      onKey: (_) {
        _toggleMute();
        _showVolumeNote();
      },
    ),
    _PlayerShortcut(
      keys: const [
        LogicalKeyboardKey.bracketLeft,
        LogicalKeyboardKey.bracketRight,
        LogicalKeyboardKey.minus,
        LogicalKeyboardKey.equal,
      ],
      // The unshifted legends, because those are the keys that are bound:
      // `equal`, not the `+` that needs Shift, and the hyphen-minus engraved
      // on the key rather than a typographic minus sign.
      hint: isDesktopPlatform
          ? '<  /  >   ·   [  /  ]   ·   -  /  ='
          : '[  /  ]   ·   -  /  =',
      label: 'player.shortcut_speed'.tr(),
      drivesPlayback: true,
      onKey: (k) => _stepSpeed(
        k == LogicalKeyboardKey.bracketRight || k == LogicalKeyboardKey.equal
            ? 1
            : -1,
      ),
    ),
    _PlayerShortcut(
      keys: const [LogicalKeyboardKey.keyF, LogicalKeyboardKey.f11],
      hint: 'F  ·  F11',
      label: 'player.fullscreen'.tr(),
      onKey: (_) => _toggleFullscreen(),
    ),
    // I: the corner player, which stays while the rest of the app is used.
    // Shift+I: the whole window as a small always-on-top player, for watching
    // over other apps — the only way above them, since a second window would
    // need a second engine that cannot share this texture.
    // I rather than P, which is already the previous episode.
    _PlayerShortcut(
      keys: const [LogicalKeyboardKey.keyI],
      hint: 'I  ·  ⇧ I',
      label: 'player.shortcut_pip'.tr(),
      available: isDesktopPlatform,
      onKey: (_) => _desktopMini || HardwareKeyboard.instance.isShiftPressed
          ? _toggleDesktopMini()
          : _openMiniPlayer(),
    ),
    _PlayerShortcut(
      keys: const [LogicalKeyboardKey.keyS],
      hint: 'S',
      label: 'player.subtitles'.tr(),
      onKey: (_) => _openSubtitleSheet(),
    ),
    _PlayerShortcut(
      keys: const [LogicalKeyboardKey.keyC],
      hint: 'C',
      label: 'player.shortcut_subtitles_toggle'.tr(),
      onKey: (_) => _toggleSubtitles(),
    ),
    _PlayerShortcut(
      keys: const [LogicalKeyboardKey.keyA],
      hint: 'A',
      label: 'player.audio_track'.tr(),
      // Printed only when the sheet would open. A stream with one audio track
      // — which is most of them — and every engine but media_kit leave this
      // key silent, and a silent key on the sheet is the lie the sheet exists
      // to avoid.
      available: _hasAudioTrackChoice,
      onKey: (_) => _openAudioTrackSheet(),
    ),
    _PlayerShortcut(
      keys: const [LogicalKeyboardKey.keyP, LogicalKeyboardKey.keyN],
      hint: 'P  /  N',
      label: 'player.shortcut_episode'.tr(),
      // Unprinted on a film, where both keys would be dead: a printed line
      // that does nothing teaches the viewer to distrust the rest of the
      // sheet.
      available: _affordances.hasEpisodes,
      onKey: (k) {
        final forward = k == LogicalKeyboardKey.keyN;
        if (forward ? _hasNextEpisode : _hasPrevEpisode) {
          _partyEpisodeNav(_episodeIndex + (forward ? 1 : -1));
        }
      },
    ),
    // The other media keys of a keyboard or a headset. Not printed: their
    // legends say it.
    _PlayerShortcut(
      keys: const [
        LogicalKeyboardKey.mediaPlay,
        LogicalKeyboardKey.mediaPause,
        LogicalKeyboardKey.mediaStop,
      ],
      hint: '',
      label: '',
      drivesPlayback: true,
      available: false,
      onKey: (k) {
        final playing = _controller?.value.isPlaying ?? false;
        if (playing != (k == LogicalKeyboardKey.mediaPlay)) _togglePlay();
      },
    ),
    _PlayerShortcut(
      keys: const [
        LogicalKeyboardKey.mediaTrackNext,
        LogicalKeyboardKey.mediaTrackPrevious,
      ],
      hint: '',
      label: '',
      available: false,
      onKey: (k) {
        final forward = k == LogicalKeyboardKey.mediaTrackNext;
        if (forward ? _hasNextEpisode : _hasPrevEpisode) {
          _partyEpisodeNav(_episodeIndex + (forward ? 1 : -1));
        }
      },
    ),
    _PlayerShortcut(
      keys: const [LogicalKeyboardKey.home, LogicalKeyboardKey.end],
      hint: 'Home  /  End',
      label: 'player.shortcut_start_end'.tr(),
      drivesPlayback: true,
      available: _canSeekByKey,
      onKey: (k) {
        final c = _controller;
        if (c == null || !c.value.isInitialized) return;
        _seekTo(
          k == LogicalKeyboardKey.home ? Duration.zero : c.value.duration,
        );
      },
    ),
    _PlayerShortcut(
      // Shift+/ arrives as the question mark on some platforms and as the
      // slash on others; it is one press either way.
      keys: const [LogicalKeyboardKey.question, LogicalKeyboardKey.slash],
      hint: '?',
      label: 'player.shortcut_help'.tr(),
      onKey: (_) => _openShortcutsSheet(),
    ),
    _PlayerShortcut(
      keys: const [LogicalKeyboardKey.escape],
      hint: 'Esc',
      label: 'player.shortcut_escape'.tr(),
      // Deliberately not marked as driving playback: a guest who may not touch
      // the stream still has to be able to leave the room.
      onKey: (_) {
        if (_panel != _SidePanel.none) {
          _closePanel();
        } else if (_isFullscreen) {
          _toggleFullscreen();
        } else {
          _exit();
        }
      },
    ),
  ];

  /// Both seek bindings, counted in arrow-steps: the arrows move one, J and L
  /// move [_kLongSeekSteps].
  ///
  /// Steps rather than seconds because the ripple counts in steps too — it
  /// adds one step's worth per call, which is what makes a double tap read
  /// "+20s". A long jump therefore has to announce itself once per step it
  /// took, or it lands thirty seconds away under an overlay that says ten.
  void _seekByKey(int steps) {
    _seekRelative(_seekStep * steps);
    for (var i = 0; i < steps.abs(); i++) {
      _showSeekRipple(steps.isNegative ? -1 : 1);
    }
  }

  /// One frame, and only on a stopped picture: a playing one stops first, as
  /// in mpv. The platform engines have no frame step, so there it is a seek of
  /// about a frame at 24 fps.
  Future<void> _stepFrame(int direction) async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    if (c.value.isPlaying) {
      _togglePlay();
      return;
    }
    if (await c.stepFrame(direction)) return;
    _seekRelative(Duration(milliseconds: 42 * direction));
  }

  void _seekToDecile(LogicalKeyboardKey key) {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final total = c.value.duration;
    if (total <= Duration.zero) return;
    // The numpad row is listed straight after the digit row, so the remainder
    // is the digit whichever half of the keyboard it came from.
    final index = _kDecileKeys.indexOf(key);
    if (index < 0) return;
    _seekTo(total * ((index % 10) / 10));
  }

  void _stepSpeed(int direction) {
    // Nearest rung rather than an exact match: a party host can set a rate that
    // is not on the ladder, and the key still has to do something sensible.
    var from = 0;
    for (var i = 1; i < _kKeyboardSpeeds.length; i++) {
      if ((_kKeyboardSpeeds[i] - _playbackSpeed).abs() <
          (_kKeyboardSpeeds[from] - _playbackSpeed).abs()) {
        from = i;
      }
    }
    final next = (from + direction).clamp(0, _kKeyboardSpeeds.length - 1);
    if (_kKeyboardSpeeds[next] != _playbackSpeed) {
      _setSpeed(_kKeyboardSpeeds[next]);
    }
  }

  void _openShortcutsSheet() {
    // Only the lines that would do something if pressed right now. The whole
    // point of a cheat-sheet is that what is printed is what you get, and the
    // filtered bindings stay bound — the key is still swallowed rather than
    // escaping into focus traversal behind the player.
    final shortcuts = [
      for (final shortcut in _playerShortcuts)
        if (shortcut.available) shortcut,
    ];
    showAdaptiveModal<void>(
      context: context,
      backgroundColor: const Color(0xFF111111),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      desktopMaxWidth: 520,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Row(
                  children: [
                    const Icon(
                      Icons.keyboard_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'player.shortcuts_title'.tr(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(color: Colors.white12, height: 1),
              for (final shortcut in shortcuts)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 128,
                        child: Text(
                          shortcut.hint,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          shortcut.label,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}

/// One desktop keyboard binding: the keys that fire it, how those keys are
/// written down, and what they do.
///
/// See [_PlayerPageState._playerShortcuts] for why the key handler and the
/// cheat-sheet are the same list.
class _PlayerShortcut {
  const _PlayerShortcut({
    required this.keys,
    required this.hint,
    required this.label,
    required this.onKey,
    this.drivesPlayback = false,
    this.available = true,
    this.repeats = false,
  });

  final List<LogicalKeyboardKey> keys;

  /// The keys as the cheat-sheet prints them, e.g. "J / L". Key legends are
  /// left untranslated — what is engraved on the key does not change with the
  /// app's language — so the one entry that is a word rather than a legend,
  /// the space bar, goes through `tr` at the call site.
  final String hint;

  /// Already localised.
  final String label;

  /// Handed the key that matched, so a single entry can cover a range: the ten
  /// digits are one binding here and one line on the sheet.
  final void Function(LogicalKeyboardKey key) onKey;

  /// Moves the picture, so a party guest who may not drive playback must not
  /// reach it. Volume, mute and the panels are local to this screen and stay
  /// open to everyone.
  final bool drivesPlayback;

  /// Whether this binding can do anything in the state the player is in right
  /// now — there is a stream, the timeline can be moved, the sheet behind the
  /// key has rows in it.
  ///
  /// It governs the cheat-sheet only. The binding stays live either way, both
  /// because the underlying action guards itself anyway and because a key the
  /// player owns should not escape into focus traversal behind it on the one
  /// frame this getter says no.
  final bool available;

  /// Whether holding the key should keep firing it.
  ///
  /// Off by default, because that is the answer everywhere except seeking and
  /// volume: autorepeat arrives at the OS repeat rate, and thirty presses a
  /// second flaps a toggle, stacks a modal sheet on itself, walks the speed
  /// ladder end to end, and — on the episode keys — tears down and
  /// re-resolves a stream per hop. Seek and volume are the two where a press
  /// is cheap and cumulative, and where holding the key is how the control is
  /// meant to be used.
  final bool repeats;
}

/// What still goes through the page's own gestures on the desktop.
const _kFingerDevices = <PointerDeviceKind>{
  PointerDeviceKind.touch,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
  PointerDeviceKind.trackpad,
};

/// How much further J and L go than the arrows. A multiple of the viewer's own
/// seek step rather than a fixed thirty seconds, so the long jump stays
/// clearly longer than the short one however the step was set in Settings.
const _kLongSeekSteps = 3;

/// The digit row followed by the numpad in the same order, so the index modulo
/// ten is the digit whichever half was pressed.
const _kDecileKeys = <LogicalKeyboardKey>[
  LogicalKeyboardKey.digit0,
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
  LogicalKeyboardKey.numpad0,
  LogicalKeyboardKey.numpad1,
  LogicalKeyboardKey.numpad2,
  LogicalKeyboardKey.numpad3,
  LogicalKeyboardKey.numpad4,
  LogicalKeyboardKey.numpad5,
  LogicalKeyboardKey.numpad6,
  LogicalKeyboardKey.numpad7,
  LogicalKeyboardKey.numpad8,
  LogicalKeyboardKey.numpad9,
];

/// The rungs [ and ] climb. Deliberately the same set the speed sheet offers
/// (player_page.panels.dart): a key that landed between its rows would leave
/// the sheet open with nothing selected.
const _kKeyboardSpeeds = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// What the keyboard can still do while the player is in the corner: play,
/// seek, volume, mute and the episode keys. The rest open a sheet or change
/// the window, and the corner has room for neither.
const _kDockKeys = <LogicalKeyboardKey>[
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.mediaPlayPause,
  LogicalKeyboardKey.mediaPlay,
  LogicalKeyboardKey.mediaPause,
  LogicalKeyboardKey.mediaStop,
  LogicalKeyboardKey.mediaTrackNext,
  LogicalKeyboardKey.mediaTrackPrevious,
  LogicalKeyboardKey.keyK,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.keyJ,
  LogicalKeyboardKey.keyL,
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.keyM,
  LogicalKeyboardKey.keyP,
  LogicalKeyboardKey.keyN,
];

/// The keys a hardware keyboard drives on an Android phone or tablet.
/// Media keys are left to the media session.
const _kAndroidPlayerKeys = <LogicalKeyboardKey>[
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
];
