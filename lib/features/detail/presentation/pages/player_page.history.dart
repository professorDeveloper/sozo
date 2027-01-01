part of 'player_page.dart';

extension _PlayerHistory on _PlayerPageState {
  /// Starts the five-second tick that keeps the resume point current.
  ///
  /// Periodic, and that is the whole point of it. This was a one-shot `Timer`,
  /// whose single callback landed at five seconds and hit the ten-second floor
  /// in [_saveHistory] — so it wrote nothing, and nothing re-armed it. The only
  /// other save was `dispose`. A viewer who started an episode and watched it
  /// straight through was relying on the player being closed politely: lose
  /// the network and kill the app, get killed by Android for memory, crash,
  /// and the session left no trace at all. Which is exactly the report.
  void _scheduleHistorySave() {
    _historyTimer?.cancel();
    _historyTimer = Timer.periodic(const Duration(seconds: 5), (t) {
      // Quiet: this tick is for surviving a kill, not for the screens under
      // the player, which catch up from the save on pause and on exit.
      // Except once a minute while docked in the corner: then the screens
      // under the player are the ones being looked at, and Continue Watching
      // should keep up.
      _saveHistory(notify: _docked && t.tick % 12 == 0);
      _jellyfinProgress();
      // Deliberately not inside _saveHistory: that returns early for a
      // finished episode, a title with no url and a session under ten seconds,
      // and none of those are reasons to leave a stale line on somebody's
      // Discord profile.
      _publishDiscordPresence();
    });
  }

  /// Stops the tick, after one last save.
  ///
  /// Called when playback stops rather than letting the timer idle: the clock
  /// behind [_bankWatchTime] is stopped too, so every further tick would bank
  /// zero and rewrite the same row.
  void _stopHistorySaves() {
    _historyTimer?.cancel();
    _historyTimer = null;
    _saveHistory();
    _jellyfinProgress(paused: true);
  }

  /// Tells Discord what is playing, if the viewer asked for that.
  ///
  /// Called on the same five-second tick as the history save. The service
  /// coalesces internally — Discord drops presence updates sent more often
  /// than roughly one every fifteen seconds — so calling it often is free and
  /// calling it rarely would mean the episode line lagged behind the episode.
  void _publishDiscordPresence() {
    if (!_hive.discordPresenceEnabled) return;

    final discord = getIt<DiscordPresenceService>();
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;

    final now = DateTime.now();
    final position = c.value.position;
    final duration = c.value.duration;
    final source = sourceName(widget.args.provider);

    discord.update(
      DiscordActivity(
        title: widget.args.title,
        // The episode line only for a series; a film has none, and an empty
        // second row on a Discord card reads as a bug.
        subtitle: widget.args.isSerial ? _episodeLabelOnly() : null,
        imageUrl: widget.args.thumbnail,
        imageText: source.isEmpty ? null : source,
        // Discord renders the elapsed bar from these, so `start` is now minus
        // the position rather than when the episode opened — which is what
        // makes seeking move the bar instead of leaving it wrong.
        startedAt: now.subtract(position),
        endsAt: duration > Duration.zero ? now.add(duration - position) : null,
        watchUrl: 'https://sozo.azamov.me/',
      ),
    );
  }

  /// Just the episode part, without the series name repeated from the line
  /// above it.
  String? _episodeLabelOnly() {
    if (_episodeIndex < 0 || _episodeIndex >= _episodes.length) {
      return null;
    }
    final ep = _episodes[_episodeIndex];
    final label = ep.label.trim();
    return label.isEmpty
        ? 'player.episode_n'.tr(args: ['${ep.episode}'])
        : label;
  }

  void _saveHistory({bool notify = true, bool flush = true}) {
    // A notifying save can still write nothing — an episode played to its
    // end returns below — so the rows the quiet ticks wrote are announced
    // first, or the screens under the player keep their old progress.
    if (notify && flush) _history.flushQuiet();
    // The clock stands still while the picture is in the floating window or on
    // the television, which only tell of a place they have played to.
    if (_awayAt == null &&
        !WatchProgress.countsAsAViewing(_playbackWatch.elapsed)) {
      return;
    }

    // Time watched since the last save, banked before anything can return
    // early. History skips a finished episode and a title with no url; the
    // seconds were still watched, and a statistics page that lost the last
    // stretch of everything somebody finished would be wrong in a way they
    // could feel.
    _bankWatchTime();

    final contentUrl = widget.args.contentUrl;
    if (contentUrl == null || contentUrl.isEmpty || _partyElsewhere) return;

    EpisodeEntity? ep;
    if (widget.args.isSerial &&
        _episodeIndex >= 0 &&
        _episodeIndex < _episodes.length) {
      ep = _episodes[_episodeIndex];
    }
    final v = _controller?.value;
    final place = KeptPlace.toWrite(
      at: _placeNow,
      of: v != null && v.isInitialized && v.duration > Duration.zero
          ? v.duration
          : _knownDuration,
      stored: _storedRow(ep),
      startedOver: _startedOver,
    );
    if (place == null) return;
    final next = ep == null ? null : _episodeAfter(ep);
    // A downloaded episode has no list, but it is still an episode — see
    // PlayerArgs.offlineEpisodeNumber.
    final offlineEp = widget.args.offlineEpisodeNumber;

    final item = HistoryItem(
      contentUrl: contentUrl,
      provider: widget.args.provider,
      title: widget.args.title,
      thumbnail: widget.args.thumbnail,
      isSerial: widget.args.isSerial || offlineEp != null,
      episodeIndex: widget.args.isSerial ? _episodeIndex : null,
      episodeNumber: ep?.episode ?? offlineEp,
      episodeLabel: ep?.label ?? widget.args.offlineEpisodeLabel,
      positionMs: place.at.inMilliseconds,
      durationMs: place.of.inMilliseconds,
      watchedAt: DateTime.now().millisecondsSinceEpoch,
      // The last episode on offer: finishing it finishes the series.
      isFinale:
          widget.args.isSerial &&
          _episodes.length > 1 &&
          next == null &&
          !_hasNextEpisode,
      place: _placeOf(ep),
      nextEpisode: next?.episode,
      nextPlace: _placeOf(next),
    );
    if (notify) {
      _historyWrite = _history.save(item);
    } else {
      _historyWrite = _history.saveQuietly(item);
    }
  }

  /// Where the viewer is, whatever the engine says of it.
  Duration get _placeNow {
    if (!_isLive) return _retryPosition;
    final v = _controller?.value;
    return v != null && v.isInitialized ? v.position : Duration.zero;
  }

  /// The row history holds for [ep], or for the film when there is no episode.
  HistoryItem? _storedRow(EpisodeEntity? ep) {
    final contentUrl = widget.args.contentUrl;
    if (contentUrl == null || contentUrl.isEmpty) return null;
    final number = ep?.episode ?? widget.args.offlineEpisodeNumber;
    // Asked for one episode, history may answer with the title's own row.
    final row = _history.get(contentUrl, episodeNumber: number);
    if (row == null || row.episodeNumber != number) return null;
    // A row from when the run was numbered differently is another episode's.
    return ep == null || HistoryEpisodes(_episodes).of(row)?.episode == number
        ? row
        : null;
  }

  /// The viewer went to [at], or the picture came back from elsewhere there.
  void _noteMoved(Duration at) {
    _lastPlayedPosition = at;
    _pendingResume = Duration.zero;
  }

  /// The loaded episode that follows [ep], whichever way the list is sorted.
  EpisodeEntity? _episodeAfter(EpisodeEntity ep) {
    EpisodeEntity? next;
    for (final e in _episodes) {
      if (e.episode <= ep.episode) continue;
      if (next == null || e.episode < next.episode) next = e;
    }
    return next;
  }

  String? _placeOf(EpisodeEntity? ep) =>
      ep?.season == null ? null : ep!.numberLabel;

  /// Adds the stretch since the last tick to the running totals.
  ///
  /// Wall-clock rather than stream position, and deliberately: a seek is not
  /// watching, and position deltas would count a scrub to the end as an hour.
  /// Paused time is not counted either — the tick only fires while playing.
  ///
  /// Nothing is recorded in incognito. The app promises that mode saves
  /// nothing, and a total quietly including those hours would make the promise
  /// false where it matters most.
  void _bankWatchTime() {
    final elapsed = _progress.bank(_playbackWatch.elapsed);
    if (elapsed <= 0) return;
    if (_hive.isIncognito) return;
    unawaited(
      _watchStats.record(seconds: elapsed, provider: widget.args.provider).then(
        (_) {
          if (getIt.isRegistered<WatchTimeUploader>()) {
            getIt<WatchTimeUploader>().onWatched();
          }
        },
      ),
    );
  }

  void _saveHistoryForNextEpisode() {
    final contentUrl = widget.args.contentUrl;
    if (contentUrl == null || contentUrl.isEmpty) return;
    if (!widget.args.isSerial) return;

    final nextIdx = _episodeIndex + 1;
    if (nextIdx >= _episodes.length) return;

    final nextEp = _episodes[nextIdx];
    final place = KeptPlace.toWrite(
      at: Duration.zero,
      of: Duration.zero,
      stored: _storedRow(nextEp),
      movedOn: true,
    );
    if (place == null) return;
    _history.save(
      HistoryItem(
        contentUrl: contentUrl,
        provider: widget.args.provider,
        title: widget.args.title,
        thumbnail: widget.args.thumbnail,
        isSerial: true,
        episodeIndex: nextIdx,
        episodeNumber: nextEp.episode,
        episodeLabel: nextEp.label,
        place: _placeOf(nextEp),
        positionMs: place.at.inMilliseconds,
        durationMs: place.of.inMilliseconds,
        watchedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  /// Reports the episode in progress to every connected tracker once it is far
  /// enough through.
  ///
  /// Fires at [_kTrackerThreshold] rather than at the very end because a viewer
  /// who skips the ending, or who closes the player on the credits, has still
  /// watched the episode — waiting for the last frame loses those entirely.
  ///
  /// Everything about this is fire-and-forget: no await on the caller's path,
  /// no snackbar, no error state. It runs during playback, and a tracker being
  /// down is not the viewer's problem to see.
  ///
  /// The guard set is shared across trackers rather than kept per tracker. One
  /// episode is one event; a MAL write that fails must not be retried by the
  /// next tick, which is exactly what a per-tracker set would cause.
  void _maybeReportTrackers() {
    // Incognito covers the trackers too. Suppressing local history while still
    // pushing the episode to AniList and MAL would leave the record in the one
    // place the viewer cannot quietly clear — someone else's server.
    if (_hive.isIncognito) return;

    final contentUrl = widget.args.contentUrl;
    if (contentUrl == null || contentUrl.isEmpty || _partyElsewhere) return;
    // Trackers file specials as titles of their own.
    if (_window.current?.season == 0) return;

    final anilist = getIt<AnilistTracker>();
    final mal = getIt<MalTracker>();
    final trakt = getIt<TraktTracker>();
    if (!anilist.isConnected && !mal.isConnected && !trakt.isConnected) {
      return;
    }

    // The window says which episode; WatchProgress decides whether to report
    // it. The movie-is-episode-1 rule, the zero-or-less guard and the
    // once-per-episode ledger all live there now.
    final offlineEp = widget.args.offlineEpisodeNumber;
    final episodeNumber = _progress.episodeToReport(
      isSerial: widget.args.isSerial || offlineEp != null,
      episodeNumber: _window.current?.episode ?? offlineEp,
    );
    if (episodeNumber == null) return;

    for (final tracker in <Future<int?> Function()>[
      if (anilist.isConnected)
        () => anilist.reportEpisode(
          provider: widget.args.provider,
          contentUrl: contentUrl,
          title: widget.args.title,
          episodeNumber: episodeNumber,
        ),
      if (mal.isConnected)
        () => mal.reportEpisode(
          provider: widget.args.provider,
          contentUrl: contentUrl,
          title: widget.args.title,
          episodeNumber: episodeNumber,
        ),
      if (trakt.isConnected && _traktApplies)
        () => trakt
            .reportWatched(
              provider: widget.args.provider,
              contentUrl: contentUrl,
              title: widget.args.title,
              isSerial: widget.args.isSerial,
              episode: episodeNumber,
              progress: _playbackPercent.clamp(80, 100).toDouble(),
            )
            .then((_) => null),
    ]) {
      unawaited(tracker().catchError((Object _) => null));
    }
  }

  /// Trakt is for films and series: not live channels, not trailers.
  bool get _traktApplies =>
      !_isLive &&
      !_partyElsewhere &&
      widget.args.provider != 'trailer' &&
      widget.args.contentUrl != null;

  double get _playbackPercent {
    final v = _controller?.value;
    if (v == null) return 0;
    final d = v.duration.inMilliseconds;
    return d <= 0 ? 0 : v.position.inMilliseconds * 100 / d;
  }

  /// "Watching now" on the viewer's Trakt profile: a start when playback
  /// starts or resumes, a pause when it pauses. Only on a change of state —
  /// the listener behind this fires on every frame.
  void _syncTraktScrobble(bool playing) {
    if (playing == _traktPlaying) return;
    _traktPlaying = playing;
    if (_hive.isIncognito || _window.current?.season == 0) return;
    final trakt = getIt<TraktTracker>();
    if (!trakt.isConnected || !_traktApplies) return;
    final c = _controller;
    if (c == null || c.value.duration.inMilliseconds <= 0) return;
    // Past the watched mark the stop has been sent; a later start or pause
    // would open a fresh "in progress" playback on Trakt for a finished one.
    if (WatchProgress.isWatched(c.value.position, c.value.duration)) return;
    final offlineEp = widget.args.offlineEpisodeNumber;
    final episode = widget.args.isSerial
        ? (_window.current?.episode ?? offlineEp ?? 0)
        : 1;
    if (episode <= 0) return;
    unawaited(
      trakt.scrobble(
        playing ? 'start' : 'pause',
        provider: widget.args.provider,
        contentUrl: widget.args.contentUrl!,
        title: widget.args.title,
        isSerial: widget.args.isSerial,
        episode: episode,
        progress: _playbackPercent,
      ),
    );
  }

  Future<void> _pingStreak() async {
    try {
      final result = await getIt<StreakService>().ping();
      if (result == null || !mounted) return;
      final milestone = result.newMilestone;
      if (milestone != null) {
        final host = _dialogContext;
        if (!host.mounted) return;
        await StreakMilestoneDialog.show(
          host,
          milestone,
          freezeAwarded: result.freezeAwarded,
          badgeTier: result.streakBadgeTier,
        );
      }
      // Independent of the milestone: a ping can both cross a milestone AND
      // consume a banked freeze to rescue a missed day. Surface the freeze
      // rescue too (re-checking mounted after the milestone dialog's await).
      if (result.freezeSaved && mounted) {
        final host = _dialogContext;
        if (host.mounted) await StreakFreezeSavedDialog.show(host);
      }
    } catch (_) {}
  }

  /// Asks which stream to keep, when there is more than one to keep.
  ///
  /// Returns the chosen url, or null if the sheet was dismissed. With a single
  /// offer there is no question to ask, so none is asked.
  Future<DownloadChoice?> _pickDownloadUrl() async {
    final offers = DownloadChoices.from(
      sources: _videoSources,
      currentIndex: _currentSourceIndex,
      currentUrl: _videoUrl,
      currentHeaders: _headers.isNotEmpty ? _headers : widget.args.headers,
      hasDirective: _extractorConfig != null,
      currentUpstreamUrl: _downloadUpstream?.url,
      currentUpstreamHeaders: _downloadUpstream?.headers ?? const {},
    );
    if (offers.isEmpty) return null;
    if (offers.length == 1) return offers.single;

    return showAdaptiveModal<DownloadChoice>(
      context: context,
      backgroundColor: const Color(0xFF111111),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
                child: Text(
                  'detail.download_choose_server'.tr(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Text(
                  widget.args.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white54, fontSize: 12.5),
                ),
              ),
              const Divider(color: Colors.white12, height: 1),
              for (final offer in offers)
                _SettingsTile(
                  icon: Icons.download_rounded,
                  label: offer.label,
                  // The current stream is the one that is certain to work,
                  // because it is the only url already resolved.
                  value: offer.isCurrent
                      ? 'detail.download_playing_now'.tr()
                      : offer.needsSniff && offer.detail.isEmpty
                      ? 'detail.download_will_resolve'.tr()
                      : offer.detail,
                  onTap: () => Navigator.of(sheetContext).pop(offer),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  /// Turns a picked offer into a downloadable url.
  ///
  /// A mirror behind an extractor directive is an embed page, so it goes
  /// through the same WebView extraction playback uses. That takes seconds and
  /// can fail, so it happens behind a barrier the viewer can see, and a failure
  /// says what to do instead rather than starting a download that would save
  /// HTML.
  Future<DownloadChoice?> _resolveChoice(DownloadChoice choice) async {
    final cfg = _extractorConfig;
    if (!choice.needsSniff || cfg == null) return choice;

    // canPop: false, because Android back would otherwise dismiss the barrier
    // and leave this method holding a pop() that lands on the PLAYER route —
    // ending playback up to 25 seconds later, mid-episode, for no visible
    // reason. Back during a resolve now does nothing; the sniff has its own
    // watchdog.
    var barrierOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      ),
    ).whenComplete(() => barrierOpen = false);
    ExtractedStream? sniffed;
    try {
      sniffed = await getIt<WebViewStreamExtractor>().extract(
        pageUrl: choice.url,
        config: cfg,
        pageHeaders: choice.headers,
      );
    } catch (_) {
      sniffed = null;
    }
    // Only ever pops the barrier: if it is already gone, popping again would
    // take the player route with it.
    if (mounted && barrierOpen) {
      barrierOpen = false;
      Navigator.of(context, rootNavigator: true).pop();
    }
    if (!mounted) return null;

    if (sniffed == null || sniffed.url.isEmpty) {
      _toast('detail.download_needs_playback'.tr());
      return null;
    }
    return DownloadChoice(
      url: sniffed.url,
      // Sniffed headers win for the same reason they do in playback: they are
      // the ones the page actually sent, and the CDN gates on exactly those.
      headers: {...choice.headers, ...sniffed.headers},
      label: choice.label,
      detail: choice.detail,
      isCurrent: false,
      sizeBytes: choice.sizeBytes,
    );
  }

  Future<void> _startDownload() async {
    // Downloading took whatever was on screen, so somebody watching 480p to
    // save data could not keep the 1080p without switching playback to it
    // first. The sheet only appears when there is a genuine choice.
    final picked = await _pickDownloadUrl();
    if (!mounted) return;
    if (picked == null || picked.url.isEmpty) return;
    final choice = await _resolveChoice(picked);
    if (!mounted || choice == null || choice.url.isEmpty) return;
    final declared = _videoSources
        .where((s) => s.videoUrl == picked.url)
        .firstOrNull;
    final selection = await chooseDownload(
      context,
      url: choice.url,
      headers: choice.headers,
      type: choice.isCurrent
          ? _mediaType
          : (declared?.type == 'iframe' ? null : declared?.type),
      height:
          declared?.height ??
          VideoOptionGroups.resolutionOf(
            choice.isCurrent ? (_currentQuality ?? '') : picked.detail,
          ),
    );
    if (!mounted || selection == null) return;
    final url = selection.url;

    EpisodeEntity? ep;
    if (widget.args.isSerial &&
        _episodeIndex >= 0 &&
        _episodeIndex < _episodes.length) {
      ep = _episodes[_episodeIndex];
    }

    // One request, built by the domain, so the player, the episode list and
    // the detail page cannot invent different ids for the same episode — which
    // is how the list once showed no progress for a download the player had
    // started, and starting it from the other screen fetched the same file
    // twice.
    final outcome = await getIt<EnqueueDownloadUseCase>()(
      DownloadRequest.video(
        contentUrl: widget.args.contentUrl ?? url,
        provider: widget.args.provider,
        title: widget.args.title,
        sourceUrl: url,
        thumbnailUrl: widget.args.thumbnail,
        // The picked mirror's own headers. Sending the playing stream's here
        // would 403 on every host but the one already on screen.
        headers: selection.headers,
        videoHeight: selection.height,
        type: selection.type,
        isSerial: widget.args.isSerial,
        episodeNumber: widget.args.isSerial && ep != null ? ep.episode : null,
        episodeLabel: ep?.label,
        mediaRef: ep?.mediaRef ?? widget.args.mediaRef,
        // The episode's subtitles go with it, the one on screen switched on
        // offline.
        subtitles: List.of(_subtitles),
        activeSubtitle: _activeSubtitleIndex,
      ),
    );
    if (!mounted) return;
    _toast(downloadOutcomeMessage(outcome), icon: Icons.download_rounded);
  }
}
