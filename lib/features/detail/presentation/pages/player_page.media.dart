// ignore_for_file: invalid_use_of_protected_member
part of 'player_page.dart';

/// The index in [cues] of the thumbnail covering [position], or -1 when none
/// does.
///
/// A two-hour film with five-second cues is around 1440 of them, and the
/// player looked for one on every pointer sample of a scrub by walking the
/// whole list. [hint] — where the previous answer was found — settles the
/// common case in a single comparison, because a finger moving across the bar
/// stays in the same cue or steps to its neighbour.
///
/// The search itself assumes the cues are in time order. They come out of the
/// track in file order and WebVTT is written chronologically, but a track that
/// is not falls through to the old walk rather than being told there is no
/// picture: a wrong answer here is a blank scrub card, which is worse than a
/// slow one. The walk also covers the honest misses — a gap between cues, and
/// anything past the end of the last one.
int vttCueIndexAt(List<VttThumbnail> cues, Duration position, {int hint = -1}) {
  if (cues.isEmpty) return -1;
  if (hint >= 0 && hint < cues.length && cues[hint].contains(position)) {
    return hint;
  }
  var low = 0;
  var high = cues.length - 1;
  while (low <= high) {
    final mid = (low + high) >> 1;
    if (position < cues[mid].start) {
      high = mid - 1;
    } else if (cues[mid].contains(position)) {
      return mid;
    } else {
      low = mid + 1;
    }
  }
  for (var i = 0; i < cues.length; i++) {
    if (cues[i].contains(position)) return i;
  }
  return -1;
}

extension _PlayerMedia on _PlayerPageState {
  bool _isHlsType(String? type) {
    final t = type?.trim().toLowerCase();
    return t == 'hls' || t == 'm3u8';
  }

  /// The format hint for playing [source]: its own when the provider stated
  /// one, else what the resolve said about the media as a whole.
  ///
  /// Switching mirror used to reuse whatever the previous mirror was played
  /// as, so going from an HLS server to an MP4 one told the engine to expect a
  /// playlist — and the decoder failure that followed was blamed on the new
  /// server.
  String? _typeOf(VideoSourceEntity? source) {
    final own = source?.type?.trim();
    return (own != null && own.isNotEmpty) ? own : _resolvedType;
  }

  /// The headers a network stream is requested with: the app's defaults, then
  /// whatever the source asked for on top (see [mediaRequestHeaders], which
  /// the downloader shares).
  ///
  /// Nothing at all for loopback — the local HLS proxy already carries the
  /// upstream headers, and it is our own server.
  Map<String, String> _mergedStreamHeaders(
    Uri uri,
    Map<String, String> sourceHeaders,
  ) {
    if (uri.host == '127.0.0.1' || uri.host == 'localhost') return {};
    return mediaRequestHeaders(
      uri,
      sourceHeaders,
      provider: widget.args.provider,
    );
  }

  /// The same headers, plus any Cloudflare clearance already earned for this
  /// host.
  ///
  /// The app can solve a challenge — [CfBypassService] does it headlessly and
  /// the interactive solver does it in front of the viewer — and the Dio
  /// client and the JS runtime both send the result. The PLAYER never did. So
  /// a stream host behind Cloudflare was fetched with no cookie at all, by the
  /// one part of the app that has to fetch it dozens of times per episode, and
  /// solving the challenge changed nothing about playback. The jar travels
  /// whole because Cloudflare pairs cf_clearance with the `__cf_bm` and
  /// `_cfuvid` it was issued alongside; the User-Agent above is already the
  /// one those were issued to, which is the other half of making them work.
  ///
  /// Best-effort: a host with nothing in the jar is the ordinary case and adds
  /// no header at all.
  Future<Map<String, String>> _streamHeaders(
    Uri uri,
    Map<String, String> sourceHeaders,
  ) async {
    final merged = _mergedStreamHeaders(uri, sourceHeaders);
    if (merged.isEmpty || merged.containsKey('Cookie')) return merged;
    try {
      final jar = await getIt<CfBypassService>().readClearance(uri.host);
      if (jar != null && jar.isNotEmpty) {
        merged['Cookie'] = jar;
        // A clearance earned here was earned as the app itself, and a source's
        // own User-Agent (a desktop Chrome, say) would void it.
        if (_cfSolved.contains(uri.host)) merged['User-Agent'] = kSozoUserAgent;
      }
    } catch (_) {
      // A stream that plays without a cookie must not fail because the jar
      // could not be read.
    }
    return merged;
  }

  Future<void> _bootstrap() async {
    final resume = widget.args.resumePosition;
    if (widget.args.isSerial) {
      await _loadEpisode(_episodeIndex, resumeAt: resume);
    } else {
      _videoSources = List.of(widget.args.videoSources);
      _resetLadder();
      _currentSourceIndex =
          _ladder(
            _videoSources,
            hasDirective: widget.args.extractor != null,
          ).initialPick() ??
          -1;
      // A serial re-resolves inside _loadEpisode and picks the directive up
      // there. A movie was resolved back on the detail page, so the only copy
      // of it is the one that travelled in the args — and without it
      // _initializeWith skips the sniff and hands the player an embed page.
      _extractorConfig = widget.args.extractor;
      final source = _currentSourceIndex >= 0
          ? _videoSources[_currentSourceIndex]
          : null;
      _currentQuality = source?.quality;
      _resolvedType = widget.args.type;
      _resolvedLive = widget.args.live;
      if (mounted) setState(() => _stage = _LoadingStage.loading);
      unawaited(_loadThumbnails(widget.args.thumbnails));
      _resolveHeaders = widget.args.headers;
      final url = source?.videoUrl ?? widget.args.movieUrl ?? '';
      // A downloaded film opens straight from disk, without the resolve that
      // hands a serial its tracks, so this is the only place its saved
      // subtitles can be picked up.
      final sidecar = await _sidecarSubtitles(url);
      if (!mounted) return;
      if (sidecar.isNotEmpty) setState(() => _subtitles = sidecar);
      await _initializeWith(
        url: url,
        // The picked source's own headers, as a serial's first play already
        // does: the top level is source 0's, and the ladder may pick another.
        headers: source != null && source.headers.isNotEmpty
            ? source.headers
            : widget.args.headers,
        type: _typeOf(source),
        resumeAt: _jellyfinResume(
          source?.videoUrl ?? widget.args.movieUrl,
          resume,
        ),
      );
      if (!mounted) return;
      _autoPickSubtitle(_subtitles);
    }
  }

  /// Loads the page holding [absoluteIndex] and plays that episode.
  ///
  /// The window is REPLACED rather than appended to. Appending would grow the
  /// list without bound across a long binge, and every index the player holds
  /// is relative to the window — so a window that changes length underneath
  /// them is worse than one that moves wholesale with `_windowStart`.
  ///
  /// A failure leaves everything as it was. Half-applying this — moving
  /// `_windowStart` without the episodes, or the reverse — would make every
  /// later index point at the wrong episode, and the first visible symptom
  /// would be the wrong title written to history.
  Future<void> _loadAcrossPage(int absoluteIndex, {Duration? resumeAt}) async {
    final generation = ++_mediaGeneration;
    final size = widget.args.pageSize;
    final contentUrl = widget.args.contentUrl;
    if (size <= 0 || contentUrl == null || contentUrl.isEmpty) return;

    final page = absoluteIndex ~/ size + 1;
    setState(() {
      _initializing = true;
      _stage = _LoadingStage.resolving;
      _errorMessage = null;
      _errorRaw = null;
    });

    final result = await getIt<GetEpisodesUseCase>()(
      contentUrl,
      page: page,
      size: size,
      sort: widget.args.sort,
      provider: widget.args.provider,
    );
    if (!mounted || generation != _mediaGeneration) return;

    switch (result) {
      case Success(:final value):
        final fetched = value.episodes;
        if (fetched.isEmpty) {
          setState(() {
            _initializing = false;
            _errorMessage = 'player.episode_page_failed'.tr();
          });
          return;
        }
        // One operation. The old pair set the list and the offset separately
        // and then recomputed the window-relative index at the call below —
        // three chances to disagree about where the playhead is.
        _leaveEpisode();
        setState(() {
          _window = _window.withPage(
            fetched,
            page: value.page,
            pageSize: size,
            absoluteIndex: absoluteIndex,
          );
        });
        await _openEpisode(_window.index, resumeAt: resumeAt);
      case Failure():
        setState(() {
          _initializing = false;
          _errorMessage = 'player.episode_page_failed'.tr();
        });
    }
  }

  /// The last word on the episode on screen, before the window moves off it.
  void _leaveEpisode() {
    _saveHistory(notify: false);
    _jellyfinStop();
  }

  /// Plays the episode at window-relative [index], from [resumeAt] or, without
  /// one, from where history says it was left. [movedOn]: because the one
  /// before it is done with.
  Future<void> _loadEpisode(
    int index, {
    Duration? resumeAt,
    bool keepRetryCount = false,
    bool movedOn = false,
  }) async {
    if (!_window.contains(index)) {
      await _pageAcrossIfNeeded(index, resumeAt: resumeAt);
      return;
    }
    _leaveEpisode();
    // After that, so that this is the row Continue finds first.
    if (movedOn) _saveHistoryForNextEpisode();
    await _openEpisode(
      index,
      resumeAt: resumeAt,
      keepRetryCount: keepRetryCount,
    );
  }

  /// Five steps, each its own method. They were one 127-line function, and the
  /// order between them was an unwritten condition: `_resetForEpisode` has to
  /// run BEFORE the teardown, or the retry path resets the very state it just
  /// set and walks back onto the mirror that failed. Naming the steps is what
  /// makes that order visible at the call site instead of implied by position
  /// inside a long body.
  Future<void> _openEpisode(
    int index, {
    Duration? resumeAt,
    bool keepRetryCount = false,
  }) async {
    final ep = _episodes[index];
    final from = resumeAt ?? KeptPlace.resumeFrom(_storedRow(ep));
    if (resumeAt == null) {
      _forgetPlace();
      _resumeNoted = false;
    }
    _resetForEpisode(index, keepRetryCount: keepRetryCount, from: from);
    final generation = await _tearDownForEpisode();
    if (!mounted || generation != _mediaGeneration) return;

    final resolved = await _resolveEpisode(ep, generation);
    if (!mounted || generation != _mediaGeneration || resolved == null) return;

    await _startPlayback(
      ep,
      resolved.value,
      generation: generation,
      lang: resolved.lang,
      resumeAt: from,
    );
  }

  /// Handles an index outside the loaded window.
  ///
  /// Returns true when it took over — the caller is done, because paging
  /// re-enters `_loadEpisode` against the new window.
  ///
  /// This is what turns "Next is greyed out at episode 100" into a series that
  /// actually plays through. It costs a network call between episodes, which is
  /// why it happens only when the window genuinely runs out.
  Future<bool> _pageAcrossIfNeeded(
    int index, {
    required Duration? resumeAt,
  }) async {
    if (_window.contains(index)) return false;
    final absolute = _windowStart + index;
    // Off the end of the SERIES, or a provider that cannot page: nothing to
    // fetch, and returning true stops the caller playing a nonexistent episode.
    if (!_window.containsAbsolute(absolute)) return true;
    if (!widget.args.isWindowed) return true;
    await _loadAcrossPage(absolute, resumeAt: resumeAt);
    return true;
  }

  /// Everything that must NOT survive from the previous episode.
  ///
  /// [keepRetryCount] is what separates "a new episode" from "another attempt
  /// at this one": the retry path passes true precisely so the ladder and the
  /// counters are left alone, and resetting them there would loop between the
  /// first two mirrors forever.
  void _resetForEpisode(
    int index, {
    required bool keepRetryCount,
    required Duration from,
  }) {
    _offSubtitleIndex = null;
    _offSubtitleTrack = null;
    _dropLateSubtitles();
    if (!keepRetryCount) {
      _stayPaused = false;
      _retryAttempts = 0;
      _lifetimeRetries = 0;
      _networkReconnects = 0;
      _channel.reset();
      _resetLadder();
      // A crop tuned for a 2.39:1 film is wrong for the 16:9 episode after it.
      _resetZoom();
    }
    // The previous episode's opening/ending times do not apply to this one,
    // and leaving them would offer a skip at the wrong minute.
    _resetSkipTimes();
    _resetEpisodeSocial();
    // A new episode is a new thing to finish. Without this, watching six in a
    // row would count as one.
    _countedComplete = false;
    _endHandled = false;
    _endOfStream.reset();
    _stallWatch.reset();
    _frameDrops.restart();
    _videoTrackAppliedFor = null;
    // The previous episode's playhead is no place to retry this one from, nor
    // is where it was headed: a resolve that fails is tried again from here.
    _lastPlayedPosition = Duration.zero;
    _pendingResume = from;
    _awayAt = null;
    // The next episode's first frame is a new "watching now" on Trakt; the
    // start replaces the previous one there, so no pause is needed first.
    _traktPlaying = false;
    _upNextDismissed = false;
    // And a new episode is a new question for the auto-translator: episode 4
    // may carry a subtitle in the viewer's language when episode 3 did not.
    _autoTranslateDone = false;
    setState(() {
      _initializing = true;
      _stage = _LoadingStage.resolving;
      _errorMessage = null;
      _errorRaw = null;
      _isCodecError = false;
      _window = _window.at(index);
      _panel = _SidePanel.none;
    });
  }

  void _dropLateSubtitles() {
    _subtitleRound++;
    _aiCaptions.clear();
  }

  /// Nothing known of the last episode's place says anything about this one's.
  void _forgetPlace() {
    _lastPlayedPosition = Duration.zero;
    _pendingResume = Duration.zero;
    _knownDuration = Duration.zero;
    _startedOver = false;
    _awayAt = null;
    _partyElsewhere = false;
  }

  /// Closes the previous stream and lets the engine settle.
  ///
  /// The delay is not decoration: disposing and immediately re-initialising a
  /// native surface is how a black frame survives into the next episode.
  Future<int> _tearDownForEpisode() async {
    // Sync is per-episode: a shift/rate tuned for the previous episode is wrong
    // here, so drop it and load whatever was saved for this one (0 / 1.0 when
    // nothing was).
    _restoreSubtitleSync();
    final generation = await _disposeController();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return generation;
  }

  /// Resolves [ep], or reports why it could not be played and returns null.
  Future<({MediaResolveEntity value, String? lang})?> _resolveEpisode(
    EpisodeEntity ep,
    int generation,
  ) async {
    final local = _localEpisode(ep);
    if (local != null) {
      _plog('playing downloaded episode ${ep.episode} from disk');
      return (
        value: MediaResolveEntity(
          videoUrl: local.url,
          type: local.type,
          headers: const {},
        ),
        lang: null,
      );
    }
    if (ep.mediaRef.isEmpty) {
      setState(() {
        _initializing = false;
        _errorMessage = PlaybackFaultKind.noSourceForEpisode.messageKey.tr();
      });
      return null;
    }

    final lang = _resolveLangForEpisode(ep);
    final resolveSw = Stopwatch()..start();
    _plog('resolving ref=${ep.mediaRef} lang=$lang');
    final prefetched = await _takePrefetched(ep, lang);
    final result = prefetched != null
        ? Success(prefetched)
        : await _resolve(
            ref: ep.mediaRef,
            provider: widget.args.provider,
            lang: lang,
          );
    _plog(
      prefetched != null
          ? 'resolve served from prefetch'
          : 'resolve completed in ${resolveSw.elapsedMilliseconds}ms',
    );
    if (!mounted || generation != _mediaGeneration) return null;

    switch (result) {
      case Success(:final value):
        return (value: value, lang: lang);
      case Failure(:final error):
        final raw = error.toString().replaceFirst('Exception: ', '');
        setState(() {
          _initializing = false;
          // Translated headline; the provider's own words go under Details.
          _errorMessage = error is ExternalLinksException
              ? raw
              : _resolveFailureMessage(raw);
          _errorRaw = raw;
          _externalLinks = error is ExternalLinksException ? error : null;
        });
        return null;
    }
  }

  /// The downloaded copy of [ep], when there is one — it plays with no
  /// network, and online it saves the resolve and the bandwidth.
  LocalVideo? _localEpisode(EpisodeEntity ep) {
    final contentUrl = widget.args.contentUrl;
    if (contentUrl == null || contentUrl.isEmpty) return null;
    if (!getIt.isRegistered<GetDownloadsUseCase>()) return null;
    return getIt<GetDownloadsUseCase>().localVideo(
      contentUrl: contentUrl,
      episodeNumber: ep.episode,
    );
  }

  /// Picks a mirror, publishes the new episode's state, and starts the stream.
  Future<void> _startPlayback(
    EpisodeEntity ep,
    MediaResolveEntity value, {
    required int generation,
    required String? lang,
    required Duration resumeAt,
  }) async {
    if (!mounted || generation != _mediaGeneration) return;
    final sources = value.videoSources;
    // `sources[0]` was taken outright here, so the remembered quality was
    // honoured on a movie and ignored on every episode of a serial — and an
    // iframe entry, which some providers put first, went straight to the
    // decoder as if it were a stream.
    final pickedIdx =
        _ladder(sources, hasDirective: value.extractor != null).initialPick() ??
        -1;
    final useSources = pickedIdx >= 0;
    final url = useSources ? sources[pickedIdx].videoUrl : value.videoUrl;
    // The picked mirror's OWN headers.
    //
    // `value.headers` is the top level, which both on-device hosts hard-code to
    // source 0's — so the moment the ladder picked anything else (a remembered
    // quality, or source 0 filtered out as unplayable) the player asked mirror
    // three for a file with mirror one's Referer and Origin. The CDN answers
    // 403 and it surfaces as a decoder failure. The manual-switch and
    // auto-retry paths already pass the source's own headers; only the first
    // play did not, which is why it looked like "some titles just don't play".
    final headers = useSources && sources[pickedIdx].headers.isNotEmpty
        ? sources[pickedIdx].headers
        : value.headers;
    _resolveHeaders = value.headers;
    // Only tracks that point at something. A source listing a track with no
    // file used to bring up the subtitle controls — style, picker — for a
    // video that has no subtitles at all.
    final subs = [
      for (final t in value.subtitles)
        if (t.file.trim().isNotEmpty) t,
    ];
    // A downloaded episode brings the subtitles kept with it — keyed on the
    // episode actually playing, not on the args, because an episode found on
    // disk never touches the args at all.
    final sidecar = await _sidecarSubtitles(url, episode: ep.episode);
    if (!mounted || generation != _mediaGeneration) return;
    subs.addAll(sidecar);

    setState(() {
      _stage = _LoadingStage.loading;
      _serverLangs = value.languagesAvailable;
      _currentLang = lang ?? value.activeLang ?? _currentLang;
      _videoSources = useSources ? List.of(sources) : const [];
      _currentSourceIndex = pickedIdx;
      _currentQuality = useSources ? sources[pickedIdx].quality : null;
      _subtitles = subs;
      _activeSubtitleIndex = -1;
      _captionFile = null;
      _secondarySubtitleIndex = -1;
      _secondaryCaptionFile = null;
      _extractorConfig = value.extractor;
      _resolvedType = value.type;
      _resolvedLive = value.live;
    });

    unawaited(_loadThumbnails(value.thumbnails));
    await _initializeWith(
      intentGeneration: generation,
      url: url,
      headers: headers,
      type: useSources ? _typeOf(sources[pickedIdx]) : value.type,
      resumeAt: _jellyfinResume(url, resumeAt),
    );
    if (!mounted || generation != _mediaGeneration) return;
    // Host announces the new episode identity (never a video URL).
    if (_errorMessage == null) _partyEmitContent(ep, _currentLang);
    _autoPickSubtitle(subs);
  }

  /// A file this app downloaded rather than a stream.
  ///
  /// Asked about the url ABOUT TO PLAY, not about the args. Only the downloads
  /// page puts a path in `movieUrl`; every other way into a downloaded episode
  /// — the detail page's Play, the episode list, and the downloads page's own
  /// "play the series" — leaves the args pointing at the source and discovers
  /// the local copy later, in [_localEpisode].
  static bool _isDownloadedFile(String url) =>
      url.startsWith('/') ||
      url.startsWith('file:') ||
      RegExp(r'^[A-Za-z]:[\\/]').hasMatch(url);

  bool get _playsDownload => _isDownloadedFile(_publicUrl ?? '');

  /// The subtitles saved beside a download, when [url] is one; empty
  /// otherwise.
  ///
  /// The id is the one the downloader stored under, which is the title's url
  /// plus the episode number — so it has to be built from the episode being
  /// played. It used to be built from [PlayerArgs.offlineEpisodeNumber], which
  /// only the downloads page's single-file route ever sets, and that route
  /// does not reach this. The effect offline was a subtitle picker showing Off
  /// and an invitation to search the internet, over an episode whose own
  /// subtitles were already on disk.
  Future<List<SubtitleEntity>> _sidecarSubtitles(
    String url, {
    int? episode,
  }) async {
    if (!_isDownloadedFile(url)) return const [];
    final contentUrl = widget.args.contentUrl ?? widget.args.movieUrl ?? '';
    if (contentUrl.isEmpty) return const [];
    return getIt<SubtitleSidecar>().load(
      DownloadRequest.videoId(
        contentUrl: contentUrl,
        episodeNumber: episode ?? widget.args.offlineEpisodeNumber,
      ),
    );
  }

  /// The subtitle this episode starts with.
  ///
  /// What the viewer chose on this title last time — the same label, or the
  /// same language from another server, or off — then the track the source
  /// marks as default, then one in the viewer's subtitle language. Extension
  /// sources mark none as default, so every episode started without
  /// subtitles and the language had to be picked again each time.
  void _autoPickSubtitle(List<SubtitleEntity> subs) {
    final contentUrl = widget.args.contentUrl ?? '';
    final remembered = contentUrl.isEmpty
        ? null
        : _titlePrefs.subtitleFor(widget.args.provider, contentUrl);
    _pendingEmbeddedChoice = null;
    if (remembered == null && _pickDesktopSubtitle(subs)) return;
    if (remembered == TitlePrefsStore.subtitleOff) {
      // Off stays off, the stream's own tracks included.
      _pendingEmbeddedChoice = TitlePrefsStore.subtitleOff;
      return;
    }
    if (remembered != null &&
        remembered.startsWith(TitlePrefsStore.embeddedSubtitle)) {
      _pendingEmbeddedChoice = remembered.substring(
        TitlePrefsStore.embeddedSubtitle.length,
      );
      // Asked once here, with the stream already open, rather than left to
      // the next controller notification: the answer may be that this stream
      // has no such track, and that answer has to reach the external list
      // below while there is still something to pick.
      _applyEmbeddedSubtitleChoice();
      return;
    }
    _pickExternalSubtitle(subs, remembered);
  }

  /// Picks one of the source's own subtitle files, [remembered] first.
  ///
  /// Separate from [_autoPickSubtitle] because the embedded path ends here
  /// too: a track remembered from inside the stream is a choice about ONE
  /// variant of the title, and the dub of the same episode carries different
  /// tracks or none at all.
  void _pickExternalSubtitle(List<SubtitleEntity> subs, String? remembered) {
    final pick = _externalSubtitleFor(subs, remembered);
    if (pick >= 0) unawaited(_loadSubtitle(pick, remember: false));
  }

  /// The row of [subs] to start with, -1 for none.
  int _externalSubtitleFor(List<SubtitleEntity> subs, String? remembered) {
    if (subs.isEmpty) return -1;
    var pick = -1;
    if (remembered != null) {
      pick = subs.indexWhere((s) => s.label == remembered);
      if (pick < 0) {
        final lang = SubtitleAutoTranslate.languageOf(remembered);
        pick = subs.indexWhere(
          (s) => SubtitleAutoTranslate.languageOf(s.label) == lang,
        );
      }
    }
    // The viewer's language before the source's default, which is usually
    // English whatever else is on offer.
    if (pick < 0) {
      final wanted = _hive.getSubtitleTranslateLang().toLowerCase();
      pick = subs.indexWhere(
        (s) => SubtitleAutoTranslate.labelMatchesLanguage(s.label, wanted),
      );
    }
    if (pick < 0) pick = subs.indexWhere((s) => s.isDefault);
    return pick;
  }

  /// Applies [_pendingEmbeddedChoice] once the stream's tracks are listed.
  ///
  /// A remembered embedded track that this stream does not carry GIVES UP and
  /// lets the external list decide, instead of waiting for a track that is
  /// never coming. That wait is the whole of "changing an anime from subtitled
  /// to dubbed stops showing subtitles": the sub is an MKV whose English text
  /// track gets remembered as `embedded:English`, the English dub is a plain
  /// stream with no text track at all, and the memory sat in front of the
  /// source's own English subtitle file for every episode afterwards.
  ///
  /// Only a choice that is still what the title remembers may give up. One
  /// carried across a quality or server switch by [_carryChoicesAcrossReload]
  /// is about the stream now playing, and trading its track for a different
  /// subtitle mid-episode is not what the viewer asked for.
  void _applyEmbeddedSubtitleChoice() {
    final choice = _pendingEmbeddedChoice;
    final c = _controller;
    if (choice == null || c == null) return;
    final tracks = c.supportsSubtitleTracks
        ? c.subtitleTracks
        : const <PlayerSubtitleTrack>[];
    if (choice == TitlePrefsStore.subtitleOff) {
      if (tracks.isEmpty) return;
      _pendingEmbeddedChoice = null;
      if (c.activeSubtitleTrackId != null) {
        unawaited(c.setSubtitleTrack(PlayerSubtitleTrack.off));
      }
      return;
    }
    final fromMemory = _remembersEmbedded(choice);
    // Empty while the engine is still opening the stream — and for good once
    // it is initialised, because readiness itself waits on the track list, so
    // a playing stream with no text track has none still to come.
    if (tracks.isEmpty && !(fromMemory && c.value.isInitialized)) return;
    _pendingEmbeddedChoice = null;
    // An external track the viewer picked since wins over the memory.
    if (_activeSubtitleIndex != -1) return;
    final lang = SubtitleAutoTranslate.languageOf(choice);
    final match =
        tracks.where((t) => t.label == choice).firstOrNull ??
        tracks
            .where((t) => SubtitleAutoTranslate.languageOf(t.label) == lang)
            .firstOrNull;
    if (match != null) {
      if (match.id != c.activeSubtitleTrackId) {
        unawaited(c.setSubtitleTrack(match.id));
      }
      return;
    }
    if (fromMemory) _pickExternalSubtitle(_subtitles, choice);
  }

  /// Whether [label] is the embedded track this title remembers, rather than
  /// one carried across a reload of the stream now playing.
  bool _remembersEmbedded(String label) {
    final contentUrl = widget.args.contentUrl ?? '';
    if (contentUrl.isEmpty) return false;
    return _titlePrefs.subtitleFor(widget.args.provider, contentUrl) ==
        '${TitlePrefsStore.embeddedSubtitle}$label';
  }

  /// The signer of the source playing [url], if it has one.
  UrlSigner? _signerFor(String url) {
    for (final s in _videoSources) {
      if (s.videoUrl == url && s.signer != null) return s.signer;
    }
    return null;
  }

  /// Before a reload for a quality or server switch: the audio and embedded
  /// subtitle choices, which live only in the controller about to go, and
  /// whether it was playing.
  void _carryChoicesAcrossReload() {
    final c = _controller;
    if (c == null) return;
    _autoplayOverride = c.value.isInitialized ? c.value.isPlaying : null;
    if (c.supportsAudioTracks && c.audioTracks.length > 1) {
      final active = c.audioTracks
          .where((t) => t.id == c.activeAudioTrackId)
          .firstOrNull;
      if (active != null) _pendingAudioChoice = (active.language, active.title);
    }
    if (c.supportsSubtitleTracks &&
        c.subtitleTracks.isNotEmpty &&
        _activeSubtitleIndex == -1) {
      final active = c.subtitleTracks
          .where((t) => t.id == c.activeSubtitleTrackId)
          .firstOrNull;
      _pendingEmbeddedChoice = active?.label ?? TitlePrefsStore.subtitleOff;
    }
  }

  /// Applies [_pendingAudioChoice] once the stream's tracks are listed:
  /// the same language and title, else the same language.
  void _applyPendingAudioChoice() {
    final c = _controller;
    final choice = _pendingAudioChoice ?? _desktopAudioChoice(c);
    if (choice == null || c == null || !c.supportsAudioTracks) return;
    final tracks = c.audioTracks;
    if (tracks.isEmpty) return;
    _pendingAudioChoice = null;
    final (lang, title) = choice;
    final match =
        tracks
            .where((t) => t.language == lang && t.title == title)
            .firstOrNull ??
        tracks.where((t) => lang != null && t.language == lang).firstOrNull ??
        (isDesktopPlatform && lang != null
            ? tracks
                  .where(
                    (t) =>
                        DesktopMemory.languageKey(t.language, t.title) == lang,
                  )
                  .firstOrNull
            : null);
    if (match != null && match.id != c.activeAudioTrackId) {
      unawaited(c.setAudioTrack(match.id));
    }
  }

  /// The index of the source this title was last watched on, if it is still
  /// offered.
  ///
  /// Null rather than a fallback, so the caller keeps its own default: a
  /// remembered mirror that has since disappeared must not silently become
  /// "whatever is at that position now", which would be a different server
  /// with the same index.
  /// The ladder over [sources], carrying everything already tried.
  SourceLadder _ladder(
    List<VideoSourceEntity> sources, {
    required bool hasDirective,
  }) => SourceLadder(
    sources: sources,
    hasDirective:
        hasDirective ||
        sources.any((s) => s.type == 'iframe' || s.type == 'webview-extract'),
    rememberedQuality: SourceLadder.rememberedQualityFor(
      _titlePrefs,
      provider: widget.args.provider,
      contentUrl: widget.args.contentUrl ?? '',
    ),
    avoidCodec: _decoderAvoidCodec,
    triedUrls: _triedSourceUrls,
    preferredHeight: _qualityPreference,
    autoCeiling: _autoCeiling,
  );

  int? get _autoCeiling {
    if (!isDesktopPlatform || !mounted) return null;
    return autoCeilingFor(View.of(context).display.size.height);
  }

  /// What to start on: this session's pick, then this title's, then the
  /// standing setting.
  int get _qualityPreference {
    final manual = _manualHeight;
    if (manual != null) return manual;
    final contentUrl = widget.args.contentUrl ?? '';
    final remembered = contentUrl.isEmpty
        ? null
        : _titlePrefs.heightChoiceFor(widget.args.provider, contentUrl);
    return remembered ?? _hive.preferredQuality;
  }

  /// The height to pin out of a parsed master, or Auto to leave the choice to
  /// the engine. See [QualityPreference.pinFor].
  ///
  /// On the platform player the source's own label counts as a pick: a master
  /// labelled "1080p" played there adaptively, and ExoPlayer starts from a
  /// bandwidth estimate — on mobile data the bottom rung — so "1080p" on the
  /// button looked like 480p on the screen. libmpv keeps its own Auto, which
  /// opens the top rendition anyway (PlayerController.hlsBitrateFor).
  int get _pinHeight {
    final idx = _currentSourceIndex;
    final source = idx >= 0 && idx < _videoSources.length
        ? _videoSources[idx]
        : null;
    return QualityPreference.pinFor(
      preference: _qualityPreference,
      labelledHeight: source == null
          ? null
          : source.height ?? VideoOptionGroups.resolutionOf(source.quality),
      adaptiveEngine: _onPlatformPlayer,
    );
  }

  /// Whether the next stream opens on the platform player (ExoPlayer,
  /// AVPlayer) rather than libmpv — the same choice
  /// `PlayerController.networkUrl` makes. An external player is neither: it
  /// is handed the url and does its own choosing.
  bool get _onPlatformPlayer =>
      _preferPlatformPlayer ||
      isAndroidEmulator ||
      (resolvePlayerEngine() == PlayerEngine.native && !_mpvForSession);

  /// Starts a fresh walk. Called wherever what is playing genuinely changes —
  /// a new episode, a new movie, an explicit pick — never on a retry, which is
  /// the whole point of keeping the set.
  void _resetLadder() {
    _triedSourceUrls.clear();
    _decoderAvoidCodec = null;
  }

  /// Whether any mirror is left. This is the condition an error screen should
  /// wait for; a single failure never was one.
  bool get _hasUntriedSource =>
      _ladder(_videoSources, hasDirective: _extractorConfig != null).next() !=
      null;

  /// Marks what is on screen as attempted, so the ladder moves past it.
  void _markCurrentTried() {
    if (_currentSourceIndex >= 0 &&
        _currentSourceIndex < _videoSources.length) {
      _triedSourceUrls.add(_videoSources[_currentSourceIndex].videoUrl);
    }
  }

  /// Downloads the chain if needed, then hands it to the player.
  ///
  /// Silent on every failure. Somebody who turned this on with no connection
  /// gets the picture they had yesterday, not an episode that will not start —
  /// and a chain that is only half fetched is never applied at all, because a
  /// missing link makes mpv fail to initialise video output, which presents as
  /// a black screen rather than as a missing enhancement.
  Future<void> _applyShaders(PlayerController controller) async {
    if (!controller.supportsShaders) return;
    if (_shaderPreset.isOff) {
      await controller.setShaders(const []);
      return;
    }
    final paths = await _shaders.ensure(_shaderPreset, _shaderTier);
    if (paths == null || paths.isEmpty || !mounted) return;
    if (!identical(controller, _controller)) return;
    await controller.setShaders(paths);
  }

  String? _resolveLangForEpisode(EpisodeEntity ep) =>
      languageToResolve(ep, _currentLang);

  List<String> _availableLangsForCurrentEpisode() {
    if (!widget.args.isSerial) return const [];
    if (_episodeIndex < 0 || _episodeIndex >= _episodes.length) {
      return const [];
    }
    final epLangs = _episodes[_episodeIndex].availableLangs;
    if (epLangs.isNotEmpty) return epLangs;
    return _serverLangs;
  }

  Future<void> _switchLang(String lang) async {
    if (!widget.args.isSerial) return;
    if (lang == _currentLang) return;
    final keepPosition = _retryPosition;
    setState(() => _currentLang = lang);
    // Both: for this title, because that is the choice being made, and as the
    // global default, because changing it here almost always means "this is
    // what I want from now on" for anything new.
    await _titlePrefs.rememberLang(
      widget.args.provider,
      widget.args.contentUrl ?? '',
      lang,
    );
    await _hive.savePreferredMediaLang(lang);
    await _loadEpisode(_episodeIndex, resumeAt: keepPosition);
  }

  Future<void> _switchQuality(
    VideoSourceEntity source, {
    bool remember = true,
    bool pickedHeight = true,
  }) async {
    // Which ROW, not which label. Two servers may both call themselves
    // "1080p", and matching on the label made the second one impossible to
    // pick: it read as the one already playing and the tap did nothing.
    var idx = _videoSources.indexOf(source);
    if (idx < 0) {
      idx = _videoSources.indexWhere((s) => s.videoUrl == source.videoUrl);
    }
    if (idx >= 0 && idx == _currentSourceIndex) {
      setState(() => _panel = _SidePanel.none);
      return;
    }
    // Remembered for this title. Plenty of shows only play on their third
    // mirror, and re-picking it every episode is the kind of chore that reads
    // as the app not working. The height is left alone on a server switch:
    // that lands on the server's first row, and recording it would quietly
    // unpin the quality.
    final height =
        source.height ?? VideoOptionGroups.resolutionOf(source.quality) ?? 0;
    if (remember && pickedHeight) _manualHeight = height;
    if (remember) {
      unawaited(
        _titlePrefs.rememberQuality(
          widget.args.provider,
          widget.args.contentUrl ?? '',
          source.quality,
        ),
      );
    }
    if (remember && pickedHeight) {
      unawaited(
        _titlePrefs.rememberHeight(
          widget.args.provider,
          widget.args.contentUrl ?? '',
          height,
        ),
      );
      _rememberDesktopQuality(height);
    }
    final keepPosition = _retryPosition;
    _carryChoicesAcrossReload();
    _retryAttempts = 0;
    _lifetimeRetries = 0;
    _channel.reset();
    // A deliberate pick is a fresh walk — the same reset the retry counters get
    // on this line, and what `_autoFallbackUsed = false` used to do here.
    // Without it the tried-set from a failed auto-walk survives, so the next
    // recoverable hiccup re-resolves and drops the viewer back onto sources[0],
    // a mirror already known to fail, off the one they just chose by hand.
    _resetLadder();
    setState(() {
      _initializing = true;
      _stage = _LoadingStage.loading;
      _errorMessage = null;
      _errorRaw = null;
      _isCodecError = false;
      _currentQuality = source.quality;
      _currentSourceIndex = idx >= 0 ? idx : _currentSourceIndex;
      _panel = _SidePanel.none;
    });
    final generation = await _disposeController();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    if (!mounted || generation != _mediaGeneration) return;
    await _initializeWith(
      intentGeneration: generation,
      url: source.videoUrl,
      // The new mirror's own headers when it has any: the previous one's
      // Referer and cookies belong to a different host.
      headers: source.headers.isNotEmpty ? source.headers : _resolveHeaders,
      type: _typeOf(source),
      resumeAt: keepPosition,
    );
  }

  /// The source this url belongs to, or null when nothing here claims it.
  ///
  /// Exact match first, because that is the common case and the only one that
  /// is certain. Then the current index, if it happens to point at something
  /// that wants a proxy — a sniffed or derived url is a different string for
  /// the same stream. Then, and only for a source that declares a proxy, a HOST
  /// match: these transforms are defined per CDN host, so a url on the host the
  /// config names is a url the config is about.
  ///
  /// Deliberately never a blind fallback to source 0. Sending an unrelated
  /// stream through another source's signing transform would produce a
  /// confidently wrong request rather than an honest direct one.
  VideoSourceEntity? _sourceForUrl(String url) {
    if (_videoSources.isEmpty) return null;
    for (final s in _videoSources) {
      if (s.videoUrl == url) return s;
    }
    if (_currentSourceIndex >= 0 &&
        _currentSourceIndex < _videoSources.length) {
      final current = _videoSources[_currentSourceIndex];
      if (current.useLocalProxy || current.dropSegments != null) return current;
    }
    final host = Uri.tryParse(url)?.host;
    if (host == null || host.isEmpty) return null;
    for (final s in _videoSources) {
      if (!s.useLocalProxy) continue;
      if (Uri.tryParse(s.videoUrl)?.host == host) return s;
    }
    return null;
  }

  Future<_ProxiedTarget?> _maybeRouteThroughLocalProxy({
    required String url,
    required Map<String, String> headers,
  }) async {
    // Found by URL, with the index only as a hint.
    //
    // This used to key entirely off `_currentSourceIndex` and then refuse to
    // proxy unless that source's url was byte-identical to the one about to
    // play. Both are fragile in a way that fails silently and unplayably: the
    // index is -1 until a ladder pick lands, it is not updated when a master
    // playlist is expanded into per-quality rows mid-play, and a mirror
    // switch, a retry or a sniffed url all arrive here with the list in a
    // state the index no longer describes.
    //
    // For an ordinary source, being wrong there costs nothing — the direct url
    // plays. For a source whose CDN only answers a signed, transformed request
    // it costs everything: uzmovi's host 301s every unsigned request to its own
    // home page, so the player is handed HTML and reports "failed to open" with
    // a url that looks perfectly reasonable.
    //
    // The url is the one thing that is true at this point, so it is what the
    // lookup uses.
    if (MediaSegmentRelay.needsManifestProxy(url)) {
      final proxied = await getIt<LocalHlsProxy>().register(
        upstreamUrl: url,
        headers: headers,
        keepOriginHeaders: true,
      );
      return _ProxiedTarget(url: proxied, headers: const {});
    }
    final source = _sourceForUrl(url);
    if (source == null) {
      _plog(
        'local proxy skipped: no source carries this url '
        '(idx=$_currentSourceIndex, count=${_videoSources.length}) — direct URL',
        level: LogLevel.warn,
      );
      return null;
    }
    if (!source.useLocalProxy && source.dropSegments == null) {
      // If this fires for a uzmovi source, the backend flag or the
      // localProxy/requestTransform maps were dropped somewhere between resolve
      // and here — the player then hits the protected CDN directly and fails.
      _plog(
        'local proxy skipped: useLocalProxy=false '
        '(transform=${source.requestTransform.isNotEmpty}, '
        'localProxy=${source.localProxy.isNotEmpty}) — direct URL',
        level: LogLevel.warn,
      );
      return null;
    }
    final upstreamHeaders = source.headers.isNotEmpty
        ? source.headers
        : headers;
    try {
      final proxied = await getIt<LocalHlsProxy>().register(
        upstreamUrl: url,
        headers: upstreamHeaders,
        localProxy: source.localProxy,
        requestTransform: source.requestTransform,
        keepOriginHeaders: source.dropSegments != null,
        dropSegments: source.dropSegments,
      );
      _plog('routing through local HLS proxy: $proxied');
      return _ProxiedTarget(url: proxied, headers: const {});
    } catch (e) {
      _plog(
        'local proxy register failed: $e — using direct url',
        level: LogLevel.warn,
      );
      return null;
    }
  }

  /// A film from the Internet Archive, read for the player over several
  /// connections. Null for everything else, which plays as it is.
  Future<_ProxiedTarget?> _maybeReadInPieces(
    String url,
    Map<String, String> headers,
  ) async {
    if (!ArchiveBridge.isFilm(widget.args.provider, url)) return null;
    try {
      final local = await getIt<RangeRelay>().register(
        url,
        headers: _mergedStreamHeaders(Uri.parse(url), headers),
      );
      _plog('reading in pieces: $url');
      return _ProxiedTarget(url: local, headers: const {});
    } catch (e) {
      _plog('range relay failed: $e — using direct url', level: LogLevel.warn);
      return null;
    }
  }

  /// The iPhone's player does not open a playlist from a file. Null leaves it
  /// the file.
  Future<String?> _serveDownload(String url, int generation) async {
    final server = getIt<DownloadServer>();
    try {
      final served = await server.open(
        url.startsWith('file:') ? Uri.parse(url).toFilePath() : url,
      );
      if (mounted && generation == _mediaGeneration) return served;
      unawaited(server.close(served));
    } catch (e) {
      _plog('download not served: $e', level: LogLevel.warn);
    }
    return null;
  }

  /// Swap a sniffed url for the one the server says is worth playing.
  ///
  /// Players that request a single rendition leave the sniffer holding one
  /// fixed quality while the master — and with it the whole ladder — sits under
  /// a derivable name. The rule comes from the server so the app never learns
  /// which site it is talking to.
  ///
  /// A derived url is a guess about someone else's naming, so it is fetched
  /// before it is trusted: anything that is not a playlist leaves the sniffed
  /// url in place. One request, and only when a rule was sent at all.
  Future<String> _applyRewrite(
    UrlRewrite? rule,
    String url,
    Map<String, String> headers,
  ) async {
    if (rule == null) return url;
    final candidate = rule.apply(url);
    if (candidate == null) return url;
    if (!rule.verify) {
      _plog('rewrite (unverified) -> $candidate');
      return candidate;
    }
    try {
      // The plain client: this is a CDN, and the app's own Dio pins the
      // backend's certificate chain — against any other host the handshake
      // fails and every rewrite looked "rejected".
      // Six seconds all in: this check stands between the viewer and the
      // first frame, and a slow CDN held it for up to 25.
      final res = await ExternalDio.instance
          .get<String>(
            candidate,
            options: Options(
              headers: headers,
              responseType: ResponseType.plain,
              validateStatus: (_) => true,
              receiveTimeout: const Duration(seconds: 6),
              extra: const {'skipAuthInterceptor': true},
            ),
          )
          .timeout(const Duration(seconds: 6));
      final body = res.data ?? '';
      if (res.statusCode == 200 && body.trimLeft().startsWith('#EXTM3U')) {
        // Verified only. The renditions are listed by
        // [_maybeExpandQualities], which keeps the adaptive entry, sets
        // heights and checks the episode; a second expansion here listed
        // every resolution twice under two servers.
        _plog('rewrite ok -> $candidate');
        return candidate;
      }
      _plog(
        'rewrite rejected (${res.statusCode}) — playing the sniffed url',
        level: LogLevel.warn,
      );
    } catch (e) {
      _plog(
        'rewrite check failed: $e — playing the sniffed url',
        level: LogLevel.warn,
      );
    }
    return url;
  }

  /// Entry point for every playback start. Resolves a page-url source to its
  /// real manifest first, then hands off to [_initializeResolved].
  ///
  /// A wrapper rather than an inline block because all eight call sites (first
  /// play, episode change, quality switch, party sync, retry, fallback) must go
  /// through the sniff — putting it here means none of them can forget.
  Future<void> _initializeWith({
    required String url,
    required Map<String, String> headers,
    required String? type,
    Duration resumeAt = Duration.zero,
    PartyPlayback? party,
    int? intentGeneration,
    bool reconnect = false,
  }) async {
    final generation = intentGeneration ?? ++_mediaGeneration;
    if (!mounted || generation != _mediaGeneration) return;
    // A wall belongs to the stream that met it; a new one starts without.
    _cfWall = null;
    // Remembered before anything rewrites it — see [_playSourceUrl].
    _playSourceUrl = url;
    _playSourceHeaders = headers;
    _pendingResume = resumeAt;
    var effUrl = url;
    var effHeaders = headers;
    var effType = type;
    var sniffedStream = false;

    // A file the device must sign itself (see UrlSigner): signed here, on
    // every start, so a retry after the token expires asks for a fresh one.
    // [_playSourceUrl] keeps the unsigned file for exactly that reason.
    final signer = _signerFor(url);
    if (signer != null) {
      final signed = await signer.sign(url, headers);
      if (!mounted || generation != _mediaGeneration) return;
      if (signed != null) {
        _plog('signed on device -> $signed');
        effUrl = signed;
      } else {
        _plog(
          'signing refused — playing the file as given',
          level: LogLevel.warn,
        );
      }
    }

    // Explicit embeds from older server builds also need device extraction.
    // A direct stream in a mixed response must never be opened as a web page.
    final cfg =
        _extractorConfig ??
        (type?.toLowerCase() == 'iframe' ||
                type?.toLowerCase() == 'webview-extract'
            ? ExtractorConfigEntity(
                hostPattern: Uri.tryParse(url)?.host ?? '',
                urlPatterns: const ['.m3u8', '.mpd', '.mp4'],
                captureHeaders: const [
                  'Referer',
                  'Origin',
                  'User-Agent',
                  'Cookie',
                ],
              )
            : null);
    _extractorConfig ??= cfg;
    final needsExtraction =
        type == null ||
        type.toLowerCase() == 'iframe' ||
        type.toLowerCase() == 'webview-extract';
    if (cfg != null &&
        needsExtraction &&
        url.isNotEmpty &&
        !_variantUrls.contains(url)) {
      _plog(
        'webview sniff: host=${cfg.hostPattern} patterns=${cfg.urlPatterns}',
      );
      final sw = Stopwatch()..start();
      final sniffed = await getIt<WebViewStreamExtractor>().extract(
        pageUrl: url,
        config: cfg,
        pageHeaders: headers,
      );
      if (!mounted || generation != _mediaGeneration) return;
      if (sniffed != null) {
        sniffedStream = true;
        effUrl = sniffed.url;
        // Sniffed headers win: they are the ones the page actually sent, and
        // the CDN gates on exactly those.
        effHeaders = sniffed.headers;
        effType = sniffed.playType;
        _plog('sniff ok in ${sw.elapsedMilliseconds}ms -> $effUrl');
        effUrl = await _applyRewrite(cfg.rewrite, effUrl, effHeaders);
        if (!mounted || generation != _mediaGeneration) return;
      } else {
        // The url in hand is the embed PAGE. Handing that to the player used to
        // cost two doomed retries and a minute of spinner before an error that
        // blamed the format — the page is HTML, so of course no extractor reads
        // it. Say what actually happened, and offer the browser, which is where
        // a player this protected does work.
        _plog(
          'sniff found no stream in ${sw.elapsedMilliseconds}ms',
          level: LogLevel.warn,
        );
        // One embed page that hid its stream used to end playback outright,
        // with every sibling mirror untried. It is one failed candidate: mark
        // it and walk on. The error below is what happens once the ladder is
        // genuinely exhausted.
        _markCurrentTried();
        if (_hasUntriedSource) {
          _autoRetrying = true;
          unawaited(_autoRetry());
          return;
        }
        setState(() {
          _initializing = false;
          _isCodecError = true;
          _errorMessage = 'player.stream_not_found'.tr();
        });
        return;
      }
    }

    // The renditions for the sheet. Awaited only when one will be pinned by
    // its URL, and then for at most two and a half seconds: this widens a
    // menu, and it used to hold the first frame back for up to 23 s on a slow
    // CDN. Left running otherwise, it still fills the sheet when it lands.
    //
    // Pin a requested height using the manifest rather than a guessed bitrate.
    // Split audio is retained in the narrowed master served by the local proxy.
    final expansion = _maybeExpandQualities(
      effUrl,
      effHeaders,
      effType,
      generation,
    );
    final wantsUrlPin = _pinHeight != QualityPreference.auto;
    VideoSourceEntity? pinned;
    if (wantsUrlPin) {
      pinned = await expansion.timeout(
        const Duration(milliseconds: 2500),
        onTimeout: () => null,
      );
    } else {
      unawaited(expansion);
    }
    if (!mounted || generation != _mediaGeneration) return;
    // Straight onto the preferred rendition rather than starting the master
    // and switching a second later: one load, and the resume point holds.
    if (pinned case final row?) {
      final idx = _videoSources.indexOf(row);
      setState(() {
        if (idx >= 0) _currentSourceIndex = idx;
        _currentQuality = row.quality;
      });
      effUrl = row.videoUrl;
      // A retry replays this; the master would come back as Auto under the
      // pinned row's label.
      _playSourceUrl = effUrl;
      _playSourceHeaders = effHeaders;
    }

    await _initializeResolved(
      generation: generation,
      url: effUrl,
      headers: effHeaders,
      type: effType,
      resumeAt: resumeAt,
      party: party,
      sniffed: sniffedStream,
      reconnect: reconnect,
    );
  }

  /// Gives the current server real quality rows, parsed out of its own master
  /// playlist.
  ///
  /// This used to happen from one place only: inside [_applyRewrite], for a
  /// provider carrying a rewrite rule that verifies, and only when the whole
  /// source list was a single entry. Most providers have no such rule. vidapi returns three HLS masters and labels them `Server 1..3`,
  /// so the sheet listed three servers, the renditions inside each were never
  /// surfaced, and nothing but the connection speed decided between 480p and
  /// 1080p. That is the "no manual quality control" report.
  ///
  /// The current entry is left exactly as it is and the renditions are inserted
  /// after it — it keeps its url, its headers and its proxy settings, so it
  /// still resolves the way it did, and it goes on being the adaptive choice.
  /// Only the server being played is fetched; the others are expanded if and
  /// when they are switched to.
  ///
  /// Costs one GET, skipped whenever there is already something to choose
  /// from. Failure is silent: this widens a menu, it does not gate playback.
  Future<VideoSourceEntity?> _maybeExpandQualities(
    String url,
    Map<String, String> headers,
    String? type,
    int generation,
  ) async {
    final idx = _currentSourceIndex;
    if (idx < 0 || idx >= _videoSources.length) return null;
    final parent = _videoSources[idx];
    // The guard used to be "this url was expanded once this session", so a
    // re-resolve that brought the same master back — an audio-language
    // switch, a retry — replaced the list and never got its rows again.
    if (!QualityPreference.shouldExpand(
      label: parent.quality,
      url: url,
      type: type,
      siblingLabels: [for (final s in _videoSources) s.quality],
    )) {
      return null;
    }
    // In flight: two expansions of one master at once would insert twice.
    if (!_expandedMasters.add(url)) return null;
    try {
      return await _expandQualities(
        parent,
        idx,
        url,
        headers,
        type,
        generation,
      );
    } finally {
      _expandedMasters.remove(url);
    }
  }

  /// Returns the row the viewer's preference pins, or null to stay on the
  /// adaptive entry.
  Future<VideoSourceEntity?> _expandQualities(
    VideoSourceEntity parent,
    int idx,
    String url,
    Map<String, String> headers,
    String? type,
    int generation,
  ) async {
    final kind = type?.toLowerCase();
    if (kind == 'dash' || url.toLowerCase().contains('.mpd')) {
      return _expandDash(parent, idx, url, headers, generation);
    }

    var base = Uri.tryParse(url);
    if (base == null) return null;

    String body;
    try {
      // The plain client, for the same reason as in [_applyRewrite]: a master
      // playlist lives on a CDN, not behind the backend's pinned chain.
      final res = await ExternalDio.instance.get<String>(
        url,
        options: Options(
          headers: headers,
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
          receiveTimeout: const Duration(seconds: 8),
          extra: const {'skipAuthInterceptor': true},
        ),
      );
      if (res.statusCode != 200) return null;
      body = res.data ?? '';
      base = res.realUri;
    } catch (_) {
      // A master that will not load is the player's problem to report, not
      // this one's — it is about to request the same url.
      return null;
    }
    if (!body.trimLeft().startsWith('#EXTM3U')) return null;

    // Keep the master for separate audio/subtitles. Narrow only its video
    // ladder, so a manual height cannot silently adapt down to 480p.
    final separateRenditions = RegExp(
      r'#EXT-X-MEDIA:[^\n]*URI=',
    ).hasMatch(body);
    final variants = bestPerHeight(parseHlsVariants(body, base));
    final rows = <VideoSourceEntity>[];
    for (final v in variants) {
      final upHeaders = headers.isNotEmpty ? headers : parent.headers;
      final selectedUrl = separateRenditions
          ? await getIt<LocalHlsProxy>().register(
              upstreamUrl: url,
              headers: upHeaders,
              hlsHeight: v.height,
              keepOriginHeaders: true,
              localProxy: parent.localProxy,
              requestTransform: parent.requestTransform,
              longLived: true,
              dropSegments: parent.dropSegments,
            )
          : v.url;
      rows.add(
        VideoSourceEntity(
          quality: '${parent.quality} · ${v.height}p',
          videoUrl: selectedUrl,
          isDefault: false,
          accessible: parent.accessible,
          height: v.height,
          type: 'hls',
          headers: upHeaders,
          useLocalProxy: !separateRenditions && parent.useLocalProxy,
          dropSegments: parent.dropSegments,
          localProxy: parent.localProxy,
          requestTransform: parent.requestTransform,
          drm: parent.drm,
        ),
      );
    }
    return _insertQualityRows(parent, idx, rows, generation, 'master playlist');
  }

  /// A DASH stream's renditions as quality rows.
  ///
  /// Each row is the same manifest, served by the local proxy with only that
  /// video Representation left in it — the player cannot then pick another.
  /// Neither engine here exposes DASH track selection, so this is the one
  /// way a DASH stream gets a manual quality.
  Future<VideoSourceEntity?> _expandDash(
    VideoSourceEntity parent,
    int idx,
    String url,
    Map<String, String> headers,
    int generation,
  ) async {
    String body;
    try {
      final res = await ExternalDio.instance.get<String>(
        url,
        options: Options(
          headers: headers,
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
          receiveTimeout: const Duration(seconds: 8),
          extra: const {'skipAuthInterceptor': true},
        ),
      );
      if (res.statusCode != 200) return null;
      body = res.data ?? '';
    } catch (_) {
      return null;
    }
    if (!DashManifest.looksLikeMpd(body)) return null;
    final reps = DashManifest.videoRepresentations(body);
    if (reps.length < 2) return null;
    // The manifest that was actually fetched, with its headers: for a
    // sniffed source the parent's url is the embed page, not the MPD.
    final upstream = url;
    final upHeaders = headers.isNotEmpty ? headers : parent.headers;
    final rows = <VideoSourceEntity>[];
    for (final r in reps) {
      try {
        final proxied = await getIt<LocalHlsProxy>().register(
          upstreamUrl: upstream,
          headers: upHeaders,
          localProxy: parent.localProxy,
          requestTransform: parent.requestTransform,
          dashRepresentation: r.id,
          longLived: true,
        );
        rows.add(
          VideoSourceEntity(
            quality: '${parent.quality} · ${r.height}p',
            videoUrl: proxied,
            isDefault: false,
            accessible: parent.accessible,
            height: r.height,
            type: 'dash',
            // The proxy carries the stream's headers upstream.
            headers: const {},
            useLocalProxy: false,
            drm: parent.drm,
          ),
        );
      } catch (_) {
        return null;
      }
    }
    return _insertQualityRows(parent, idx, rows, generation, 'dash manifest');
  }

  /// Inserts the rows after the adaptive entry and returns the one the
  /// viewer's preferred quality pins, if any.
  Future<VideoSourceEntity?> _insertQualityRows(
    VideoSourceEntity parent,
    int idx,
    List<VideoSourceEntity> rows,
    int generation,
    String from,
  ) async {
    // One rendition beside the adaptive entry is not a choice, and a quality
    // control that opens onto a single row reads as broken — the same rule the
    // engine track list follows.
    if (rows.length < 2) return null;

    _plog(
      '$from -> ${rows.length} qualities for '
      '"${parent.quality}" (${rows.map((e) => e.height).join(", ")})',
    );
    if (!mounted || generation != _mediaGeneration) return null;
    if (_currentSourceIndex != idx || !identical(_videoSources[idx], parent)) {
      return null;
    }
    _variantUrls.addAll(rows.map((r) => r.videoUrl));
    setState(() {
      _videoSources = [
        ..._videoSources.take(idx + 1),
        ...rows,
        ..._videoSources.skip(idx + 1),
      ];
    });
    // The rows did not exist when the episode chose its source, so without
    // this a pick of "Server · 720p" fell back to Auto on every next episode.
    final want = QualityPreference.pick(
      rows.map((r) => r.height ?? 0),
      _pinHeight,
    );
    if (want == null) return null;
    return rows.where((r) => r.height == want).firstOrNull;
  }

  void _applyRememberedVideoTrack() {
    final c = _controller;
    // Once per controller, not once per episode: a quality or server switch,
    // a retry on another mirror or a movie's reload all build a new one, and
    // each came back up on mpv's top rendition with the pick forgotten.
    if (c == null || identical(_videoTrackAppliedFor, c)) return;
    if (!c.supportsVideoTracks) return;
    final tracks = c.videoTracks;
    if (tracks.isEmpty) return;
    _videoTrackAppliedFor = c;
    final want = QualityPreference.pick(
      tracks.where((t) => !t.isAuto).map((t) => t.displayHeight ?? 0),
      _qualityPreference,
    );
    if (want == null) return;
    final match = tracks
        .where((t) => !t.isAuto && t.displayHeight == want)
        .firstOrNull;
    if (match != null && match.id != c.activeVideoTrackId) {
      unawaited(c.setVideoTrack(match.id));
    }
  }

  Future<void> _initializeResolved({
    required int generation,
    required String url,
    required Map<String, String> headers,
    required String? type,
    Duration resumeAt = Duration.zero,
    PartyPlayback? party,
    bool sniffed = false,
    bool reconnect = false,
  }) async {
    if (!mounted || generation != _mediaGeneration) return;
    if (url.isEmpty) {
      setState(() {
        _initializing = false;
        _errorMessage = PlaybackFaultKind.emptyUrl.messageKey.tr();
      });
      return;
    }

    // A quality row made before the phone slept may be on a port that is gone.
    if (LocalHlsProxy.isAddress(url)) {
      url = await getIt<LocalHlsProxy>().reach(url);
      if (!mounted || generation != _mediaGeneration) return;
    }

    // A magnet or .torrent link is not a stream, and handing one to ExoPlayer
    // produces a bare "Source error". Turning it into a local HTTP stream here
    // — the single funnel every playback path passes through — means Sozo's own
    // torrent search, a CloudStream plugin that returns a magnet, and a pasted
    // deeplink all behave identically, instead of each growing its own version.
    final torrent =
        TorrentLinks.isTorrentLink(url) || TorrentStreamUrl.parse(url) != null;
    if (!kStoreEdition && torrent) {
      final handle = await TorrentPlayback.prepareLink(
        context,
        url,
        engine: _torrentEngine,
        title: widget.args.title,
      );
      if (!mounted || generation != _mediaGeneration) return;
      // Null means the user declined the privacy warning, cancelled, or the
      // swarm never answered — all of which prepareLink has already reported.
      // Closing is the honest response; an error screen would be a second
      // message about the same thing.
      if (handle == null) {
        setState(() => _initializing = false);
        Navigator.of(context).maybePop();
        return;
      }
      _torrentHash = handle.hash;
      url = handle.url.toString();
      // Whatever the plugin claimed the type was described the torrent, not
      // the file inside it, and the server serves plain ranged bytes.
      type = 'progressive';
      headers = const {};
    }

    final stopwatch = Stopwatch()..start();
    final isFileUri = url.startsWith('file://');
    final isLocal = url.startsWith('/') || isFileUri;
    final isHls = _isHlsType(type) || url.toLowerCase().contains('.m3u8');
    final isDash =
        type?.trim().toLowerCase() == 'dash' ||
        url.toLowerCase().contains('.mpd');
    _isHls = isHls;
    _isDash = isDash && !isHls;

    final relayed = isLocal || isHls || isDash
        ? null
        : await _maybeReadInPieces(url, headers);
    final served = isLocal && isHls && isIosPlatform
        ? await _serveDownload(url, generation)
        : null;
    final proxied = !isLocal && isHls
        ? await _maybeRouteThroughLocalProxy(url: url, headers: headers)
        : relayed;
    if (!mounted || generation != _mediaGeneration) return;
    final effectiveUrl = served ?? proxied?.url ?? url;
    final effectiveHeaders = proxied?.headers ?? headers;
    _downloadUpstream =
        relayed != null ||
            proxied != null && MediaSegmentRelay.needsManifestProxy(url)
        ? (url: url, headers: headers)
        : null;
    _relayedUrl = relayed == null && served == null ? null : url;

    final fmt = isHls
        ? 'hls'
        : isDash
        ? 'dash'
        : (type ?? 'progressive');
    PlayerLog.instance.setContext({
      'url': effectiveUrl,
      'type': fmt,
      'local': isLocal.toString(),
      'quality': _currentQuality,
    });
    _plog('loading url: $effectiveUrl');
    _plog('type: $fmt (raw=${type ?? 'unknown'}) local: $isLocal');

    // Engine = External player. Sozo still does the hard part — extraction,
    // header-gated proxying, picking the quality — and then hands the resolved
    // URL to VLC / MX Player. That happens HERE, before a controller exists:
    // it used to happen after `initialize()`, which opened the stream in-app
    // first — network, a decoder, and on some sources the one use of a
    // single-use token — only to pause it again, the opposite of what the note
    // in media_controller promises. Resume position is NOT carried across: the
    // intent has no standard extra for it, so the external app starts from zero.
    if (ExternalPlayer.isSupported &&
        resolvePlayerEngine() == PlayerEngine.external) {
      _videoUrl = effectiveUrl;
      _headers = isLocal
          ? const {}
          : _mergedStreamHeaders(Uri.parse(effectiveUrl), effectiveHeaders);
      _mediaType = type;
      _plog('external engine — handing off to a third-party player');
      setState(() {
        _initializing = false;
        _errorMessage = null;
        _errorRaw = null;
        _isCodecError = false;
      });
      await _handOffToExternalPlayer();
      return;
    }

    PlayerController controller;
    if (served != null) {
      controller = PlayerController.servedHls(
        Uri.parse(served),
        videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: false),
        onDisposed: () => unawaited(getIt<DownloadServer>().close(served)),
      );
      _headers = const {};
    } else if (isLocal && isHls) {
      final fileUri = isFileUri
          ? Uri.parse(effectiveUrl)
          : Uri.file(effectiveUrl);
      controller = PlayerController.networkUrl(
        fileUri,
        preferPlatform: _preferPlatformPlayer,
        preferMediaKit: _mpvForSession,
        formatHint: VideoFormat.hls,
        videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: false),
      );
      _headers = const {};
    } else if (isLocal) {
      final file = isFileUri
          ? File(Uri.parse(effectiveUrl).toFilePath())
          : File(effectiveUrl);
      controller = PlayerController.file(
        file,
        preferPlatform: _preferPlatformPlayer,
        preferMediaKit: _mpvForSession,
        videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: false),
      );
      _headers = const {};
    } else {
      final uri = Uri.parse(effectiveUrl);
      final mergedHeaders = await _streamHeaders(uri, effectiveHeaders);
      if (!mounted || generation != _mediaGeneration) return;

      _plog('provider: ${widget.args.provider}');
      _plog('headers (${mergedHeaders.length}):');
      mergedHeaders.forEach((k, v) {
        _plog('  $k: $v');
      });

      // The source being played decides whether this stream is encrypted, so
      // it is read here rather than carried on the page: switching quality or
      // mirror can move between an encrypted rendition and a clear one, and the
      // backend has to follow.
      final drm =
          _currentSourceIndex >= 0 && _currentSourceIndex < _videoSources.length
          ? _videoSources[_currentSourceIndex].drm
          : null;
      if (drm != null) _plog('drm: $drm');

      PlayerController.mpvHlsBitrate =
          (_qualityPreference == QualityPreference.auto
              ? _autoBitrate
              : null) ??
          MpvAutoQuality.startBitrate(
            preference: _qualityPreference,
            network: _qualityPreference == QualityPreference.auto
                ? await _networkKind()
                : NetworkKind.unknown,
            ceiling: _autoCeiling,
          );
      if (!mounted || generation != _mediaGeneration) return;
      controller = PlayerController.networkUrl(
        uri,
        httpHeaders: mergedHeaders,
        preferPlatform: _preferPlatformPlayer,
        preferMediaKit: _mpvForSession,
        formatHint: isHls
            ? VideoFormat.hls
            : isDash
            ? VideoFormat.dash
            : null,
        videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: false),
        drm: drm,
      );
      _headers = mergedHeaders;
    }
    _controller = controller;
    _videoUrl = effectiveUrl;
    _mediaType = type;
    // Known BEFORE the first frame, not after it. A channel that is down at the
    // moment you open it fails during initialize(), and the error path has to
    // already know it is looking at a broadcast — otherwise the one case that
    // most needs reconnecting is the one that gets a dead end.
    if (type == 'live' || widget.args.type == 'live' || _resolvedLive) {
      _isLive = true;
    }

    // Bounded: see [startupBudget] for why neither engine can be left to it
    // and how long each kind of stream gets. A start that runs out lands in
    // the catch below like any other failure — "timeout" is recoverable, so
    // the walk moves to the next server under the "Switching to …" notice,
    // and only an exhausted ladder reaches the error screen. A controller
    // that hands the stream from libmpv to the platform player mid-start
    // gives the new engine its own allowance.
    final budget = startupBudget(
      local: isLocal,
      torrent: torrent,
      sniffed: sniffed,
      live: _isLive,
      relayed: relayed != null,
    );
    try {
      final init = controller.initialize();
      if (budget == null) {
        await init;
      } else {
        await withinStartupBudget(
          init,
          budget: budget,
          restarts: controller.backendSwitches,
        );
      }
      _plog('initialize completed in ${stopwatch.elapsedMilliseconds}ms');
      if (!mounted ||
          generation != _mediaGeneration ||
          !identical(_controller, controller)) {
        await controller.dispose();
        return;
      }
      if (controller.value.hasError) {
        throw StateError(
          controller.value.errorDescription ?? 'Player initialization failed',
        );
      }
      final dur = controller.value.duration;
      // What the caller said, OR what the duration implies. The declared type is
      // the reliable half: a live channel with a DVR window reports a perfectly
      // finite duration and would otherwise be treated as a file.
      _isLive =
          _mediaType == 'live' ||
          widget.args.type == 'live' ||
          _resolvedLive ||
          dur <= Duration.zero ||
          dur.inHours >= 12;
      PlayerLog.instance.setContext({
        'live': _isLive.toString(),
        'duration': _isLive ? 'live' : dur.toString(),
      });
      _plog('initialized — ${_isLive ? 'LIVE stream' : 'duration $dur'}');

      // Counted here, where a decoded frame actually exists — not where play
      // was tapped. The gap between the two is the whole failure surface this
      // app has, and an event fired on the tap would report every black screen
      // as a successful play.
      getIt<Analytics>().track(
        AnalyticsEvent.playbackStarted,
        props: {
          AnalyticsProp.provider: widget.args.provider,
          AnalyticsProp.engine: resolvePlayerEngine().id,
          AnalyticsProp.kind: _isLive ? 'live' : (widget.args.type ?? 'video'),
        },
      );

      // Preview decoding starts only when the viewer scrubs. Eager warming
      // opens a second video decoder while a high-resolution stream starts.
      controller.addListener(_majorChange);
      controller.seekRefused.addListener(_seekRefusal);
      await controller.setLooping(false);
      if (!mounted || generation != _mediaGeneration) return;
      if (party != null) {
        // Watch2Gether: ignore the local resume point and align to the party.
        //
        // A bare assignment, unlike the one in _applyRemoteSync, and only
        // because this method ends in a setState of its own a few lines below —
        // the Speed button's label is repainted by that. It is written here
        // rather than there because the awaits in between read it.
        if (PartyRules.needsRateChange(_playbackSpeed, party.rate)) {
          _playbackSpeed = party.rate;
        }
        await controller.setPlaybackSpeed(_playbackSpeed);
        await _reapplyVolume(controller);
        if (!mounted || generation != _mediaGeneration) return;
        if (!_isLive) {
          final expected = party.expectedPositionAt(DateTime.now());
          if (expected > 0) {
            await controller
                .seekTo(Duration(milliseconds: (expected * 1000).round()))
                .timeout(RetryPolicy.openingSeekLimit);
          }
        }
        if (!mounted || generation != _mediaGeneration) return;
        if (party.isPlaying) await _playWhenSeen(controller);
      } else {
        await controller.setPlaybackSpeed(_playbackSpeed);
        await _reapplyVolume(controller);
        if (!mounted || generation != _mediaGeneration) return;
        if (resumeAt > Duration.zero && !_isLive) {
          await controller
              .seekTo(resumeAt)
              .timeout(RetryPolicy.openingSeekLimit);
        }
        if (_isLive) _pendingResume = Duration.zero;
        if (!mounted || generation != _mediaGeneration) return;
        // Paused, if that is what was asked for — but only for the episode
        // somebody opened. An auto-advance is already playing by definition:
        // the preference is about the app starting a stream on its own when a
        // page is opened, and refusing to continue a run somebody is already
        // watching would be a different setting entirely.
        //
        // After a quality or server switch, what the viewer had: a paused
        // viewer stays paused, a playing one keeps playing whatever the
        // setting says.
        final autoplay =
            _autoplayOverride ??
            (!_stayPaused && (!_hive.startPaused || _autoAdvanced));
        _autoplayOverride = null;
        if (autoplay) await _playWhenSeen(controller);
      }
      _plog('play started — total ${stopwatch.elapsedMilliseconds}ms');
      _schedulePreviewWarm(generation);
      _noteResumed(resumeAt);
      // Against the source that SERVED this, which is the whole point.
      //
      // Searching well and playing are different skills, and until now the only
      // evidence the source order was built on came from the search: a source
      // that answers in 200ms and then cannot produce a stream sat ahead of one
      // that takes a second and always plays. This is the first moment anything
      // knows a stream actually reached a frame.
      //
      // Here rather than at resolve time: a resolved url is not a playing one.
      // A dead mirror, a 403 on the first segment and a codec the device cannot
      // decode all resolve perfectly and never play.
      //
      // `widget.args.provider` is the serving source without qualification:
      // switching source mid-episode builds a whole new PlayerArgs around the
      // new provider rather than swapping a url underneath this one.
      unawaited(SourceHealthStore().recordPlay(widget.args.provider));
      // Guarded, because everything between initialize() and here is awaited —
      // a seek, a speed change, the play itself — and a slow source spends
      // seconds in that stretch. Seconds spent staring at a spinner is exactly
      // when someone backs out, and coming back to a disposed State throws.
      if (!mounted || generation != _mediaGeneration) return;
      // After play, not before: mpv rejects equalizer properties until a video
      // output exists, so applying it any earlier silently does nothing and the
      // profile appears not to work on the first episode of a session.
      if (!_colorProfile.isNeutral) {
        unawaited(controller.setColorProfile(_colorProfile));
      }
      // Unawaited, and deliberately after playback is running: the first use
      // downloads up to 300 KB of shader source, and making the episode wait
      // on that would turn an enhancement into a delay. The picture sharpens a
      // moment in, which is the right trade — nobody notices the transition,
      // everybody notices a player that will not start.
      unawaited(_applyShaders(controller));
      setState(() {
        _initializing = false;
        _errorMessage = null;
        _errorRaw = null;
        _isCodecError = false;
      });
      _scheduleHide();
      // After the duration is known: AniSkip uses episode length to reject
      // submissions timed against a different cut. Unawaited because a skip
      // offer is an extra — playback must never wait on a third-party lookup.
      unawaited(_loadSkipTimes());
      unawaited(_loadEpisodeSocial());
      // After the provider's own tracks have been set, so it can see whether
      // one of them already reads in the viewer's language. Unawaited and
      // silent unless it finds something: playback must never wait on it.
      unawaited(_maybeAutoTranslate());
    } catch (e) {
      _plog('initialization failed: $e', level: LogLevel.error);
      if (!mounted || generation != _mediaGeneration) return;
      final code = e is PlatformException ? e.code : null;
      final raw = e is PlatformException ? (e.message ?? e.code) : e.toString();
      getIt<Analytics>().track(
        AnalyticsEvent.playbackFailed,
        props: {
          AnalyticsProp.provider: widget.args.provider,
          AnalyticsProp.engine: resolvePlayerEngine().id,
          AnalyticsProp.reason: _isDecoderError(raw) ? 'codec' : 'load',
        },
      );
      // A reconnect after a dropped connection that met the network still
      // down: the same server again, after a longer wait, while the in-place
      // budget lasts. Walking to another mirror here would spend the ladder on
      // a phone that is simply offline.
      if (reconnect &&
          RetryPolicy.shouldReconnectInPlace(
            message: raw,
            isLive: _isLive,
            reconnects: _networkReconnects,
          )) {
        _networkReconnects++;
        _autoRetrying = true;
        unawaited(_reconnectInPlace());
        return;
      }
      // Not after a start that ran out of time: a challenge answers at once,
      // and probing a host that is trickling would only add its own wait
      // before the next server.
      if (code != 'channel-error' &&
          e is! TimeoutException &&
          !_isDecoderError(raw) &&
          !_isLive &&
          await _solveStreamCloudflare(generation)) {
        return;
      }
      if (!mounted || generation != _mediaGeneration) return;
      String msg;
      if (code == 'channel-error') {
        msg = PlaybackFaultKind.engineUnavailable.messageKey.tr();
      } else if (_isDecoderError(raw)) {
        // The codec is the likeliest culprit, so siblings encoded the same way
        // go to the back of the ladder rather than being tried in turn.
        _decoderAvoidCodec =
            _currentSourceIndex >= 0 &&
                _currentSourceIndex < _videoSources.length
            ? _videoSources[_currentSourceIndex].codec
            : null;
        // Marked first: _hasUntriedSource asks whether anything is LEFT, and
        // the mirror that just failed to decode is not. Testing before marking
        // counted it as a candidate, so a single-mirror codec failure spent a
        // snackbar, a teardown and a full re-resolve arriving back at the same
        // undecodable file instead of saying so immediately.
        _markCurrentTried();
        if (_hasUntriedSource) {
          _retryAttempts++;
          _lifetimeRetries++;
          _autoRetrying = true;
          _autoRetry();
          return;
        }
        _isCodecError = true;
        msg = PlaybackFaultKind.unsupportedFormat.messageKey.tr();
      } else if (_isLive &&
          _lifetimeRetries < _kMaxLiveRetries &&
          _channel.again()) {
        // A channel that would not open is very often a channel that will open
        // in a moment — the origin was mid-restart, or the playlist rolled. The
        // same reconnect the mid-playback path uses applies here.
        _retryAttempts++;
        _lifetimeRetries++;
        _autoRetrying = true;
        _liveReconnect();
        return;
      } else if (_isRecoverableError(raw) &&
          _retryAttempts < 2 &&
          _lifetimeRetries < _kMaxLifetimeRetries) {
        _plog(
          'recoverable error, retrying (attempt ${_retryAttempts + 1})',
          level: LogLevel.warn,
        );
        _retryAttempts++;
        _lifetimeRetries++;
        _autoRetrying = true;
        _autoRetry();
        return;
      } else {
        // A refusal is not the end of the walk.
        //
        // `_isRecoverableError` above means "re-opening THIS url might help".
        // Everything it rejects — a 403, a 404, a dead host — lands here, and
        // that is PRECISELY the case where another mirror is the answer: the
        // file is gone from this server, not from all of them. The branch
        // simply printed the error, so a title with five mirrors gave up on
        // the first one that 404'd with four untried.
        //
        // [RetryPolicy] already encodes this, with tests. It had no caller at
        // all — the page hand-rolled the same decision and got the last case
        // wrong. Marked tried first, because `_hasUntriedSource` asks what is
        // LEFT and the mirror that just failed is not.
        if (!_isLive) _markCurrentTried();
        final action = RetryPolicy.decide(
          message: raw,
          isLive: _isLive,
          attempts: _retryAttempts,
          lifetime: _lifetimeRetries,
          hasUntriedSource: _hasUntriedSource,
        );
        if (action == RetryAction.nextSource && _hasUntriedSource) {
          _plog('refused here, trying another source', level: LogLevel.warn);
          _retryAttempts++;
          _lifetimeRetries++;
          _autoRetrying = true;
          _autoRetry();
          return;
        }
        msg = _exhaustedMessage(raw, timedOut: e is TimeoutException);
      }
      setState(() {
        _initializing = false;
        _errorMessage = msg;
        _errorRaw = raw;
      });
    }
  }

  /// A failure, in the viewer's language.
  ///
  /// Classification lives in [PlaybackFault] where it can be tested without a
  /// widget; this only renders it. The engine's own words are kept in
  /// [_errorRaw] and shown under Details on the error screen.
  String _faultMessage(PlaybackFault fault) => fault.messageKey.tr();

  /// A failed resolve, as a headline: a named fault when there is one, else
  /// "no link from this source". The raw message is the error's details.
  String _resolveFailureMessage(String raw) {
    final fault = PlaybackFault.classify(raw);
    return fault.kind == PlaybackFaultKind.unknown
        ? 'player.fault.resolve_failed'.tr()
        : fault.messageKey.tr();
  }

  String _humanizeError(String raw) =>
      _faultMessage(PlaybackFault.classify(raw));

  /// What the error screen says once nothing is left to try. See
  /// [PlaybackFault.exhaustedKey]: a dropped connection by name, several
  /// failed servers as such, a start that never produced a frame as a
  /// timeout — not the last server's raw sentence or a Dart TimeoutException.
  String _exhaustedMessage(String raw, {bool timedOut = false}) {
    final key = PlaybackFault.exhaustedKey(
      raw,
      timedOut: timedOut,
      serversTried: _triedSourceUrls.length,
    );
    if (key != null) return key.tr();
    return raw.isEmpty
        ? PlaybackFaultKind.unknown.messageKey.tr()
        : _humanizeError(raw);
  }

  /// Whether the device simply cannot decode this stream.
  ///
  /// Distinct from a recoverable error, and the distinction is the whole point:
  /// a decoder that lacks the profile will lack it again in a second, so
  /// retrying the same url is a guaranteed second failure and a wasted wait.
  /// The right move is a different source, which is what the caller does with
  /// this.
  ///
  /// Both platforms are covered here. Only the iOS spellings were, so on
  /// Android a 4K HEVC Main10 file on a device with no such decoder fell
  /// through to the retry branch and was fetched twice — the log reads
  /// "recoverable error, retrying (attempt 1)" against
  /// `format_supported=NO_EXCEEDS_CAPABILITIES`, which is precisely the one
  /// thing that cannot be recovered by trying again.
  /// Both classifiers moved to [RetryPolicy], where they are testable without
  /// a controller. These forward so the twenty-odd call sites did not have to
  /// change in the same commit.
  static bool _isDecoderError(String raw) => RetryPolicy.isDecoderError(raw);

  bool _isRecoverableError(String msg) => RetryPolicy.isRecoverableError(msg);

  /// Keeps the screen awake while the video is running, and only then.
  ///
  /// The hold used to be taken when the player opened and dropped when it
  /// closed, so a paused episode left on screen held the phone awake until the
  /// battery gave out — pause, put it down, come back to a hot phone. Nothing
  /// is watching a paused frame.
  ///
  /// Idempotent: WakelockHolds is a set, so repeating the same state is free
  /// and this can be called from a listener that fires on every tick.
  void _syncWakelock(bool playing) {
    final want = playing && _hive.keepScreenOn;
    if (want == _wakelockHeld) return;
    _wakelockHeld = want;
    if (want) {
      WakelockHolds.acquire(this);
    } else {
      WakelockHolds.release(this);
    }
  }

  void _onMajorChange() {
    final c = _controller;
    if (c == null) return;
    final v = c.value;

    // A failed stream can go on reading as playing, and the error screen kept
    // the computer awake all night.
    _syncWakelock(v.isPlaying && !(isDesktopPlatform && v.hasError));
    _syncPlayerSystem();
    _syncTraktScrobble(v.isPlaying);
    if (_isLive) {
      _channel.observe(
        position: v.position,
        playing: v.isPlaying && !v.isBuffering && !v.hasError,
        now: _now,
      );
    }
    _applyEmbeddedSubtitleChoice();
    _applyPendingAudioChoice();
    _applyRememberedVideoTrack();
    if (v.isInitialized &&
        !v.hasError &&
        v.position > Duration.zero &&
        _awayAt == null) {
      _lastPlayedPosition = v.position;
      if (v.position > _pendingResume) _pendingResume = Duration.zero;
      if (!_isLive && v.duration > Duration.zero) _knownDuration = v.duration;
    }

    if (v.hasError) {
      // Waiting on an error is not watching, and it may last all night.
      _playbackWatch.stop();
      if (_wasPlaying) {
        _wasPlaying = false;
        _stopHistorySaves();
      }
      final msg = v.errorDescription;
      if (msg != null && msg != _lastError && mounted) {
        _onPlaybackError(c, msg);
      }
      return;
    }
    if (v.isInitialized) {
      _retryAttempts = 0;
      _autoRetrying = false;
    }

    var changed = false;
    if (v.isInitialized != _wasInitialized) {
      _wasInitialized = v.isInitialized;
      changed = true;
    }
    if (v.isPlaying != _wasPlaying) {
      _wasPlaying = v.isPlaying;
      changed = true;
      if (_isPip) _refreshPipActions();
      if (v.isPlaying) {
        _stayPaused = false;
        SoloSound.take(
          this,
          _yieldSound,
          engineTakesFocus: c.handlesAudioFocus,
        );
        _playbackWatch.start();
        _scheduleHistorySave();
      } else {
        _playbackWatch.stop();
        _stopHistorySaves();
      }
    }
    if (!_streakPingScheduled && _playbackWatch.elapsed.inSeconds >= 60) {
      _streakPingScheduled = true;
      _pingStreak();
    }
    if (v.isBuffering != _wasBuffering) {
      _wasBuffering = v.isBuffering;
      changed = true;
      if (v.isBuffering) _onBufferingStall(c);
    }
    if (v.isInitialized &&
        !identical(_orientedFor, c) &&
        v.size.width > 0 &&
        v.size.height > 0) {
      _orientedFor = c;
      _autoOrient(v.size);
    }

    if (v.isInitialized && v.duration.inMilliseconds > 0) {
      if (WatchProgress.isWatched(v.position, v.duration)) {
        _maybeReportTrackers();
        // Counted at the same threshold the trackers use, and once per
        // episode: a viewer who scrubs back and forth across the 85% mark must
        // not add a completion each time they cross it.
        if (!_countedComplete) {
          _countedComplete = true;
          if (!_hive.isIncognito) {
            unawaited(_watchStats.recordCompleted());
            if (widget.args.provider != 'trailer') {
              unawaited(StarPrompt.episodeCompleted());
            }
          }
        }
      }

      _updateActiveSkip(v.position);
      _tickEpisodeSocial(v.position);
      _maybePrefetchNext(v.position, v.duration);

      if (_checkEnd()) return;
    }

    if (changed && mounted) setState(() {});
  }

  /// What to do about a stream that failed mid-playback: the same one again,
  /// another mirror, or the reason on screen.
  void _onPlaybackError(PlayerController c, String msg) {
    _lastError = msg;
    _plog('playback error: $msg', level: LogLevel.error);
    // The connection went away under a stream that was playing: the same
    // server, where the viewer was, before anything else. Walking to the
    // next mirror is for a server that failed; this one was fine a moment
    // ago (log_2e4886: a vidapi episode lost twice to a phone whose
    // connection dropped, not to vidapi).
    _networkReconnects = RetryPolicy.networkReconnectsSpent(
      reconnects: _networkReconnects,
      playedSinceLast: _playbackWatch.elapsed - _networkReconnectWatch,
    );
    if (!_autoRetrying &&
        RetryPolicy.shouldReconnectInPlace(
          message: msg,
          isLive: _isLive,
          reconnects: _networkReconnects,
        )) {
      _networkReconnects++;
      _networkReconnectWatch = _playbackWatch.elapsed;
      _autoRetrying = true;
      unawaited(_reconnectInPlace());
      return;
    }
    // A live channel reconnects rather than giving up: a drop mid-broadcast
    // is the normal case, not a broken source. It also reconnects on errors
    // a file would call fatal — a 403 or a 404 on a live edge is usually a
    // rotated token or a segment that expired while we were away, and the
    // next playlist fetch has the current one.
    if (!_autoRetrying &&
        (_isLive
            ? _lifetimeRetries < _kMaxLiveRetries && _channel.again()
            : _retryAttempts < 2 &&
                  _lifetimeRetries < _kMaxLifetimeRetries &&
                  _isRecoverableError(msg))) {
      _retryAttempts++;
      _lifetimeRetries++;
      _autoRetrying = true;
      if (_isLive) {
        _liveReconnect();
      } else {
        _autoRetry();
      }
      return;
    }
    // A decoder failure mid-playback is the same fault as one at init: this
    // encode does not play on this device, another mirror may. _isRecoverable
    // deliberately returns false for it, so without this the walk stopped
    // here with untried mirrors left and the viewer had to open Quality and
    // pick one by hand.
    // mpv that played and then failed: once, the same stream at the same
    // place with software decoding, before this server is given up on.
    if (!_autoRetrying &&
        !_isLive &&
        c.isMpv &&
        !_mpvSoftwareRetried &&
        _lastPlayedPosition > Duration.zero &&
        PlaybackFault.classify(msg).kind != PlaybackFaultKind.network) {
      _mpvSoftwareRetried = true;
      PlayerController.mpvHwdec = 'no';
      _autoRetrying = true;
      _plog(
        'mpv failed mid-playback — reopening with hwdec=no',
        level: LogLevel.warn,
      );
      unawaited(_reopenAt(_retryPosition, autoplay: true));
      return;
    }
    if (!_autoRetrying && _isDecoderError(msg)) {
      _decoderAvoidCodec =
          _currentSourceIndex >= 0 && _currentSourceIndex < _videoSources.length
          ? _videoSources[_currentSourceIndex].codec
          : null;
      _markCurrentTried();
      if (_hasUntriedSource && _lifetimeRetries < _kMaxLifetimeRetries) {
        _retryAttempts++;
        _lifetimeRetries++;
        _autoRetrying = true;
        _autoRetry();
        return;
      }
      setState(() => _isCodecError = true);
    }
    // A dropped connection that outlasted the reconnects is said in the
    // viewer's language (PlaybackFault.classify), not as ffmpeg's
    // "tcp: ffurl_read returned 0xffffff92". The raw line is kept for
    // the Cloudflare check and the report.
    setState(() {
      _errorMessage = _humanizeError(msg);
      _errorRaw = msg;
    });
    // Given up on, a channel that only stood still could play on under the card.
    if (_isLive && !_autoRetrying) unawaited(_disposeController());
  }

  /// Reopens a stream that stopped arriving and never said so. iPhone only:
  /// the other engines time out by themselves.
  void _checkFrozen() {
    final c = _controller;
    if (c == null || !mounted || !isIosPlatform) return;
    final v = c.value;
    final frozen = _frozen.observe(
      playing:
          v.isInitialized &&
          v.isPlaying &&
          !v.isCompleted &&
          !v.hasError &&
          !_initializing &&
          !_autoRetrying &&
          !_cast.isCasting &&
          _sliderDragValue.value == null,
      position: v.position,
      bufferedTo: v.buffered.isEmpty ? Duration.zero : v.buffered.last.end,
      now: _now,
    );
    if (!frozen) return;
    _plog('nothing arriving at ${v.position}', level: LogLevel.warn);
    _onPlaybackError(c, RetryPolicy.frozenStream);
  }

  /// Looks for the end of the episode: the last two seconds, the engine's
  /// completion, or a playhead stuck just short of the end (an overstated
  /// duration). Also run once a second, since a stuck playhead sends no
  /// updates. True when it moved on to the next episode.
  bool _checkEnd() {
    final c = _controller;
    if (c == null || !mounted || _isLive) return false;
    final v = c.value;
    if (!v.isInitialized || v.hasError || v.duration <= Duration.zero) {
      return false;
    }
    final ended = _endOfStream.observe(
      position: v.position,
      duration: v.duration,
      isCompleted: v.isCompleted,
      isPlaying: v.isPlaying,
      isBuffering: v.isBuffering,
      now: _now,
    );
    if (!ended) return false;
    _plog('episode ended at ${v.position} of ${v.duration}');
    return _onEpisodeEnded();
  }

  bool _onEpisodeEnded() {
    // Guests in a party never self-advance — they wait for the host's next
    // party:content. The host auto-advances and emits it.
    final guestInParty = _inParty && !_isPartyHost;
    // Auto-advance is opt-out. A sleep timer set to "end of episode" parks
    // here instead, through the same path as auto-advance being off, so the
    // episode is marked finished either way.
    if (!guestInParty &&
        !_sleepAtEpisodeEnd &&
        !_upNextDismissed &&
        _hive.autoPlayNextEpisode &&
        widget.args.isSerial &&
        _hasNextEpisode) {
      // A continuation, so "start paused" does not stop a run in progress.
      _autoAdvanced = true;
      _loadEpisode(_episodeIndex + 1, movedOn: true);
      return true;
    }
    if (!_endHandled) {
      _endHandled = true;
      _recordFinishedWithoutAdvancing();
    }
    if (_sleepAtEpisodeEnd) unawaited(_fireSleepTimer());
    return false;
  }

  /// mpv Auto: a stall during playback counts toward stepping down a rung.
  void _onBufferingStall(PlayerController c) {
    if (!c.isMpv ||
        _isLive ||
        !_isHls ||
        _qualityPreference != QualityPreference.auto ||
        _lastPlayedPosition <= Duration.zero ||
        _autoRetrying) {
      return;
    }
    if (_stallWatch.recordStall(_now)) unawaited(_lowerAutoQuality(c));
  }

  bool get _canLowerQuality =>
      _isHls &&
      !_isLive &&
      _qualityPreference == QualityPreference.auto &&
      !_stallWatch.disabled &&
      !_autoRetrying &&
      PlayerController.mpvHlsBitrate != 'min';

  /// Every five seconds of playing on a computer: is it keeping up?
  Future<void> _checkFrameDrops() async {
    final c = _controller;
    final v = c?.value;
    final life = WidgetsBinding.instance.lifecycleState;
    if (c == null ||
        v == null ||
        !c.isMpv ||
        !v.isPlaying ||
        v.isBuffering ||
        v.playbackSpeed > 1 ||
        // A window nobody sees is not drawn, and mpv counts that as drops.
        (life != null &&
            life != AppLifecycleState.resumed &&
            life != AppLifecycleState.inactive)) {
      _frameDrops.restart();
      return;
    }
    final load = await c.playbackLoad();
    if (load == null || !mounted || !identical(c, _controller)) return;
    if (!_frameDrops.observe(load, _now)) return;
    final size = v.size;
    final relief = nextRelief(
      hwdec: load.hwdec,
      height: QualityPreference.displayHeight(
        size.width.round(),
        size.height.round(),
      ),
      canLower: _canLowerQuality,
      done: _reliefs,
    );
    _plog(
      'dropping frames (${load.dropped}, hwdec ${load.hwdec}) — $relief',
      level: LogLevel.warn,
    );
    if (relief == null) return;
    _reliefs.add(relief);
    if (relief == PcRelief.lowerQuality) {
      await _lowerAutoQuality(c, reason: 'player.quality_lowered_pc');
    } else {
      await c.relieve(relief);
    }
  }

  Future<void> _lowerAutoQuality(
    PlayerController c, {
    String reason = 'player.quality_lowered',
  }) async {
    final current = PlayerController.mpvHlsBitrate;
    final size = c.value.size;
    final next = MpvAutoQuality.stepDown(
      currentHeight: QualityPreference.displayHeight(
        size.width.round(),
        size.height.round(),
      ),
      current: current,
    );
    if (next == null) return;
    _autoBitrateBefore ??= current;
    _autoBitrate = next;
    _plog('$reason — hls-bitrate $current -> $next', level: LogLevel.warn);
    _toast(
      reason.tr(),
      icon: Icons.network_check_rounded,
      duration: const Duration(seconds: 6),
      action: 'player.undo'.tr(),
      onAction: () => unawaited(_undoLowerQuality()),
    );
    _autoRetrying = true;
    await _reopenAt(
      _retryPosition,
      autoplay: c.value.isPlaying || c.value.isBuffering,
    );
  }

  Future<void> _undoLowerQuality() async {
    final before = _autoBitrateBefore;
    if (before == null) return;
    _stallWatch.disable();
    _autoBitrate = before;
    _autoBitrateBefore = null;
    _plog('lowered quality undone — hls-bitrate $before');
    final v = _controller?.value;
    await _reopenAt(
      _retryPosition,
      autoplay: v == null || v.isPlaying || v.isBuffering,
    );
  }

  /// Wi-Fi or a cable, mobile data, or unknown — for Auto's starting rung.
  Future<NetworkKind> _networkKind() async {
    try {
      final r = await Connectivity().checkConnectivity().timeout(
        const Duration(milliseconds: 600),
      );
      if (r.contains(ConnectivityResult.wifi) ||
          r.contains(ConnectivityResult.ethernet)) {
        return NetworkKind.unmetered;
      }
      if (r.contains(ConnectivityResult.mobile)) return NetworkKind.cellular;
    } catch (_) {}
    return NetworkKind.unknown;
  }

  /// Opens what is playing again, on the same server, at [at]: a lower mpv
  /// rung, software decoding, or another engine.
  Future<void> _reopenAt(Duration at, {required bool autoplay}) async {
    if (!mounted) return;
    final url = _playSourceUrl ?? _videoUrl;
    if (url == null) {
      _autoRetrying = false;
      return;
    }
    final headers = _playSourceUrl != null ? _playSourceHeaders : _headers;
    final type = _playSourceType;
    _autoplayOverride = autoplay;
    setState(() {
      _initializing = true;
      _stage = _LoadingStage.loading;
      _errorMessage = null;
      _errorRaw = null;
      _isCodecError = false;
    });
    final generation = await _disposeController();
    if (!mounted || generation != _mediaGeneration) return;
    await _initializeWith(
      intentGeneration: generation,
      url: url,
      headers: headers,
      type: type,
      resumeAt: at,
    );
    if (mounted && generation == _mediaGeneration) _autoRetrying = false;
  }

  /// "Try with the mpv engine" on the error screen: this stream, from where it
  /// was, on media_kit. Only for this player.
  Future<void> _tryWithMpv() async {
    _plog('codec fault on the native engine — trying mpv for this session');
    _mpvForSession = true;
    _preferPlatformPlayer = false;
    await _reopenAt(_retryPosition, autoplay: true);
  }

  /// A vertical clip turns the phone to portrait, and the next landscape
  /// video turns it back. A choice the viewer made by hand is left alone.
  void _autoOrient(Size size) {
    if (!isMobilePlatform || isTvPlatform || _isPip) return;
    final vertical = size.width / size.height < 1;
    if (vertical && !_isPortrait) {
      _autoPortrait = true;
      unawaited(_toggleOrientation());
    } else if (!vertical && _isPortrait && _autoPortrait) {
      _autoPortrait = false;
      unawaited(_toggleOrientation());
    }
  }

  Future<void> _reapplyVolume(PlayerController controller) async {
    if (!isDesktopPlatform) return;
    try {
      await _desktopVolume.applyTo(
        controller.setVolume,
        max: controller.maxVolume,
      );
    } catch (_) {}
  }

  /// What history says once an episode has played out and nothing advanced.
  ///
  /// This used to call `_history.remove(contentUrl)` for everything, on every
  /// tick of the last two seconds. For a film that is right — finished, so it
  /// leaves Continue Watching. For a series it did nothing useful: episode rows
  /// are keyed per episode, so the finished one stayed at 99% and Continue
  /// kept offering to resume the episode just watched. Now a series moves its
  /// resume point to the next episode, the same row auto-advance would have
  /// written, and the last episode of a show is left alone — an ongoing show
  /// gets new episodes, and its row is how the viewer finds them.
  void _recordFinishedWithoutAdvancing() {
    final url = widget.args.contentUrl;
    if (url == null || url.isEmpty) return;
    // A downloaded episode of a series is not a finished film: its row is the
    // episode's, and the series row it would remove is not this file's to drop.
    if (widget.args.offlineEpisodeNumber != null) return;
    if (!widget.args.isSerial) {
      unawaited(_history.remove(url));
      return;
    }
    if (_hasNextEpisode) _saveHistoryForNextEpisode();
  }

  /// Reconnects a dropped live channel, backing off between attempts.
  ///
  /// Deliberately NOT [_autoRetry]: that one's first move is to fall through to
  /// the next quality source, which for a channel with a single url is a no-op,
  /// and its second is to surface an error. A broadcast has nowhere else to go —
  /// the same url IS the channel — so this reopens it, waits longer each time,
  /// and keeps the last frame on screen instead of flashing an error at somebody
  /// whose stream will be back in two seconds.
  Future<void> _liveReconnect() async {
    if (!mounted) return;
    final intent = ++_mediaGeneration;
    final attempt = _channel.attempt;
    _plog('live stream dropped — reconnecting (attempt $attempt)');

    setState(() {
      _stage = _LoadingStage.loading;
      _errorMessage = null;
      _errorRaw = null;
      _isCodecError = false;
    });

    await Future<void>.delayed(_liveRetryBackoff(attempt - 1));
    await _awaitConnectivity(const Duration(seconds: 30));
    if (!mounted || intent != _mediaGeneration) return;

    final url = _playSourceUrl ?? _videoUrl;
    if (url == null) {
      _autoRetrying = false;
      return;
    }
    final headers = _playSourceUrl != null ? _playSourceHeaders : _headers;
    final type = _playSourceType;
    final generation = await _disposeController();
    if (!mounted || generation != _mediaGeneration) return;
    if (!_channel.wantsNewLink || !await _resolveChannelAgain(generation)) {
      await _initializeWith(
        intentGeneration: generation,
        url: url,
        headers: headers,
        type: type,
      );
    }
    if (mounted && generation == _mediaGeneration) _autoRetrying = false;
  }

  /// Asks the source for the channel's address again and opens that, on the
  /// server that was playing if it is still there. False when nobody can be
  /// asked or there was no answer, and the old address is all there is.
  Future<bool> _resolveChannelAgain(int generation) async {
    final ref = _window.current?.mediaRef ?? widget.args.mediaRef;
    if (ref == null || ref.isEmpty || _partyElsewhere) return false;
    final result = await _resolve(
      ref: ref,
      provider: widget.args.provider,
      lang: _currentLang,
    );
    if (!mounted || generation != _mediaGeneration) return true;
    if (result is! Success<MediaResolveEntity>) return false;
    final value = result.value;
    final sources = value.videoSources;
    var index = sources.indexWhere((s) => s.quality == _currentQuality);
    if (index < 0) {
      index =
          _ladder(
            sources,
            hasDirective: value.extractor != null,
          ).initialPick() ??
          -1;
    }
    final source = index < 0 ? null : sources[index];
    final url = source?.videoUrl ?? value.videoUrl;
    if (url.isEmpty) return false;
    _resolveHeaders = value.headers;
    setState(() {
      _videoSources = List.of(sources);
      _currentSourceIndex = index;
      _currentQuality = source?.quality;
      _extractorConfig = value.extractor;
      _resolvedType = value.type;
      _resolvedLive = value.live;
    });
    _plog('channel resolved again -> $url');
    await _initializeWith(
      intentGeneration: generation,
      url: url,
      headers: source != null && source.headers.isNotEmpty
          ? source.headers
          : value.headers,
      type: _typeOf(source),
    );
    return true;
  }

  Future<void> _autoRetry() async {
    if (!mounted) return;

    // Where they were, read before anything tears the controller down.
    //
    // A recoverable error is usually a connection that went away — a lift, a
    // tunnel, a handover — and the viewer has not asked to start again. Every
    // branch below re-initialises, and until this was captured all three did
    // it at zero: a drop thirty-eight minutes into an episode restarted it,
    // and then the five-second save wrote 0:05 over the position on disk and
    // `dispose`'s sync pushed that to every other device. Quality and language
    // switches have always carried the position through; a retry is the same
    // move for a worse reason.
    final keepPosition = _retryPosition;

    // Every remaining mirror, in ladder order — not `+ 1` once and done.
    _markCurrentTried();
    final nextIdx = _ladder(
      _videoSources,
      hasDirective: _extractorConfig != null,
    ).next();
    if (nextIdx != null) {
      final next = _videoSources[nextIdx];
      // The same from -> to screen a manual pick gets, with the attempt count
      // and a way out. Read before _currentQuality moves to the new row.
      final step = ServerSwitch.automatic(
        from: _currentServer,
        to: VideoOptionGroups.serverOf(next.quality),
        attempt: _lifetimeRetries,
      );
      setState(() {
        _initializing = true;
        _stage = _LoadingStage.loading;
        _errorMessage = null;
        _errorRaw = null;
        _isCodecError = false;
        _currentSourceIndex = nextIdx;
        _currentQuality = next.quality;
        _serverSwitch = step;
      });
      _tvFocusStopSwitch();
      try {
        final generation = await _disposeController();
        await Future<void>.delayed(const Duration(milliseconds: 350));
        if (!mounted || generation != _mediaGeneration) return;
        await _initializeWith(
          intentGeneration: generation,
          url: next.videoUrl,
          headers: next.headers.isNotEmpty ? next.headers : _resolveHeaders,
          type: _typeOf(next),
          resumeAt: keepPosition,
        );
        if (mounted && generation == _mediaGeneration) _autoRetrying = false;
      } finally {
        // Not a later step's overlay, which a failure here may have set up.
        if (mounted && identical(_serverSwitch, step)) {
          setState(() => _serverSwitch = null);
        }
      }
      return;
    }

    // Nothing else to switch to: the same source again, re-resolved for a
    // serial or reopened for a film, on the same screen as a switch, with the
    // attempt count and Stop.
    final again = ServerSwitch.retrySame(
      to: _currentServer ?? _episodeTitle(),
      attempt: _lifetimeRetries,
    );
    setState(() {
      _initializing = true;
      _stage = widget.args.isSerial
          ? _LoadingStage.resolving
          : _LoadingStage.loading;
      _errorMessage = null;
      _errorRaw = null;
      _isCodecError = false;
      _serverSwitch = again;
    });
    _tvFocusStopSwitch();
    try {
      final generation = await _disposeController();
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted || generation != _mediaGeneration) return;
      if (widget.args.isSerial) {
        _autoRetrying = false;
        await _loadEpisode(
          _episodeIndex,
          keepRetryCount: true,
          resumeAt: keepPosition,
        );
        return;
      } else if (_videoUrl != null) {
        await _initializeWith(
          intentGeneration: generation,
          // Same reason as the manual retry: re-run what produced the stream,
          // not the stream. See [_playSourceUrl].
          url: _playSourceUrl ?? _videoUrl!,
          headers: _playSourceUrl != null ? _playSourceHeaders : _headers,
          type: _playSourceType,
          resumeAt: keepPosition,
        );
      } else {
        _autoRetrying = false;
        await _bootstrap();
        return;
      }
      if (mounted && generation == _mediaGeneration) _autoRetrying = false;
    } finally {
      if (mounted && identical(_serverSwitch, again)) {
        setState(() => _serverSwitch = null);
      }
    }
  }

  /// On TV, the Stop of an automatic switch takes focus as it appears.
  void _tvFocusStopSwitch() {
    if (!isTvPlatform) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _tvStopSwitchFocus.context != null) {
        _tvStopSwitchFocus.requestFocus();
      }
    });
  }

  /// The viewer's Stop on an automatic server switch.
  ///
  /// Drops the stream being opened and shows the error screen, which already
  /// offers Try again, the server list and other sources.
  Future<void> _stopAutoSwitch() async {
    if (!mounted || _serverSwitch?.automatic != true) return;
    _plog('automatic server switch stopped by the viewer');
    setState(() {
      _serverSwitch = null;
      _initializing = false;
      _autoRetrying = false;
      _isCodecError = false;
      _errorMessage = 'player.auto_switch_stopped'.tr();
      _errorRaw = null;
    });
    // Bumps the generation, so the start in flight bails at its next check
    // and disposes whatever it had opened.
    await _disposeController();
  }

  /// Where a retry picks up: the playhead, else the last position the stream
  /// reported while playing, else where the start was headed.
  ///
  /// Reading the controller alone restarted episodes from 0:00. ExoPlayer
  /// replaces its whole value on an error (video_player's
  /// `VideoPlayerValue.erroneous`), and a controller that failed to start has
  /// no position at all — so a drop thirty minutes in, or a second attempt
  /// after a first one that did not open, began the episode again.
  Duration get _retryPosition {
    if (_isLive) return Duration.zero;
    final v = _controller?.value;
    return KeptPlace.now(
      playhead:
          _awayAt ??
          (v != null && v.isInitialized && !v.hasError
              ? v.position
              : Duration.zero),
      reached: _lastPlayedPosition,
      heading: _pendingResume,
    );
  }

  /// The type to re-open [_playSourceUrl] with.
  ///
  /// Its source's own when a source carries that url: [_mediaType] is what
  /// was finally played, so for an embed page it is the type the sniff found
  /// ("hls"), and re-opening the page with it skipped the sniff and handed
  /// the page itself to the decoder.
  String? get _playSourceType {
    final url = _playSourceUrl;
    if (url != null) {
      for (final s in _videoSources) {
        if (s.videoUrl == url) return _typeOf(s);
      }
    }
    return _mediaType;
  }

  /// Re-opens the stream that was playing, on the same server and where it
  /// was, after its connection dropped.
  ///
  /// The counterpart of [_liveReconnect] for a file: wait a little longer
  /// each time ([RetryPolicy.networkBackoff]), and for the device to report a
  /// network at all, then start the same source again at the same position.
  /// Bounded by [RetryPolicy.maxNetworkReconnects]; after that a drop goes
  /// the ordinary way, to another mirror or a fresh resolve.
  Future<void> _reconnectInPlace() async {
    if (!mounted) return;
    final intent = ++_mediaGeneration;
    final attempt = _networkReconnects;
    final at = _retryPosition;
    _plog(
      'connection dropped at $at — reconnecting in place (attempt $attempt)',
      level: LogLevel.warn,
    );
    setState(() {
      _initializing = true;
      _stage = _LoadingStage.loading;
      _errorMessage = null;
      _errorRaw = null;
      _isCodecError = false;
    });
    _toast('player.reconnecting'.tr(), icon: Icons.wifi_rounded);
    await Future<void>.delayed(RetryPolicy.networkBackoff(attempt - 1));
    if (!_playsDownload) {
      await _awaitConnectivity(const Duration(seconds: 30));
    }
    if (!mounted || intent != _mediaGeneration) return;

    final url = _playSourceUrl ?? _videoUrl;
    if (url == null) {
      _autoRetrying = false;
      return;
    }
    final headers = _playSourceUrl != null ? _playSourceHeaders : _headers;
    final type = _playSourceType;
    final generation = await _disposeController();
    if (!mounted || generation != _mediaGeneration) return;
    await _initializeWith(
      intentGeneration: generation,
      url: url,
      headers: headers,
      type: type,
      resumeAt: at,
      reconnect: true,
    );
    if (mounted && generation == _mediaGeneration) _autoRetrying = false;
  }

  /// Waits, up to [limit], for the device to report a network again.
  ///
  /// Reconnecting while the phone has none fails at once and spends an
  /// attempt; waiting for the radio is what a person would do. Best-effort:
  /// a platform that cannot tell is treated as online.
  Future<void> _awaitConnectivity(Duration limit) async {
    bool online(List<ConnectivityResult> r) =>
        r.any((c) => c != ConnectivityResult.none);
    final connectivity = Connectivity();
    try {
      if (online(await connectivity.checkConnectivity())) return;
      final back = Completer<void>();
      final sub = connectivity.onConnectivityChanged.listen((r) {
        if (online(r) && !back.isCompleted) back.complete();
      });
      try {
        await back.future.timeout(limit, onTimeout: () {});
      } finally {
        await sub.cancel();
      }
    } catch (_) {}
  }

  Future<int> _disposeController() async {
    _jellyfinStop();
    final generation = ++_mediaGeneration;
    _hideTimer?.cancel();
    _idle.cancel();
    // Nobody is watching while the next stream opens. No save: on the way to
    // another episode the window has moved already.
    _playbackWatch.stop();
    _historyTimer?.cancel();
    _historyTimer = null;
    final c = _controller;
    _controller = null;
    unawaited(FramePreviewService.close());
    if (c != null) {
      c.removeListener(_majorChange);
      c.seekRefused.removeListener(_seekRefusal);
      try {
        await c.pause();
      } catch (_) {}
      await c.dispose();
    }
    if (isDesktopPlatform) _syncWakelock(false);
    if (generation != _mediaGeneration) return generation;
    _wasPlaying = false;
    _wasBuffering = false;
    _wasInitialized = false;
    _lastError = null;
    return generation;
  }

  String _episodeTitle() {
    if (!widget.args.isSerial) {
      final offline = widget.args.offlineEpisodeNumber;
      if (offline == null) return widget.args.title;
      final label = widget.args.offlineEpisodeLabel?.trim() ?? '';
      return '${widget.args.title} · ${label.isEmpty ? 'home.ep_number'.tr(args: ['$offline']) : label}';
    }
    final ep = _episodes[_episodeIndex];
    final fallback = 'player.episode_n'.tr(args: ['${ep.episode}']);
    final label = ep.label.trim().isEmpty ? fallback : ep.label;
    return '${widget.args.title} · $label';
  }

  Future<void> _playWithSystemPlayer() async {
    final url = _publicUrl;
    if (url == null || _preferPlatformPlayer) return;
    final headers = Map<String, String>.of(_headers);
    final type = _mediaType;
    final position = _retryPosition;
    setState(() {
      _preferPlatformPlayer = true;
      _initializing = true;
      _stage = _LoadingStage.loading;
      _errorMessage = null;
      _errorRaw = null;
      _isCodecError = false;
    });
    final generation = await _disposeController();
    if (!mounted || generation != _mediaGeneration) return;
    await _initializeWith(
      url: url,
      headers: headers,
      type: type,
      resumeAt: position,
      intentGeneration: generation,
    );
  }

  /// Whether a stream that would not open is behind a Cloudflare challenge,
  /// and if so, getting past it.
  ///
  /// The player engines report a refused stream as "failed to open" and no
  /// more, so the host is asked once the same way and the answer read (see
  /// [probeCloudflare]). A challenge is first solved headlessly and the same
  /// source started again, with the clearance (see [_streamHeaders]). One
  /// that wants a person is left for the error screen: [_cfWall] puts a
  /// "Solve Cloudflare" there that opens the solver on this host. Returns true
  /// when it has taken over, so the caller stops.
  Future<bool> _solveStreamCloudflare(int generation) async {
    if (kStoreEdition) return false;
    final url = _videoUrl;
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null || !uri.scheme.startsWith('http')) return false;
    if (uri.host == '127.0.0.1' || uri.host == 'localhost') return false;
    if (!_cfChecked.add(uri.host)) return false;

    final wall = await probeCloudflare(uri, _headers);
    if (!mounted || generation != _mediaGeneration) return true;
    if (wall == CloudflareWall.blocked) {
      _plog('${uri.host} is blocking with Cloudflare — nothing to solve');
    }
    if (wall != CloudflareWall.challenge) return false;

    _plog('${uri.host} is behind a Cloudflare challenge — solving');
    final cookies = await getIt<CfBypassService>().solve(
      host: uri.host,
      url: uri.toString(),
      userAgent: kSozoUserAgent,
      timeout: const Duration(seconds: 20),
    );
    if (!mounted || generation != _mediaGeneration) return true;
    if (cookies == null || cookies.isEmpty) {
      _plog('the challenge wants a person', level: LogLevel.warn);
      _cfWall = uri;
      return false;
    }
    _plog('challenge solved headlessly — starting the stream again');
    _cfSolved.add(uri.host);
    unawaited(_retry());
    return true;
  }

  /// The solver, in front of the viewer, for the stream host in [_cfWall].
  Future<bool> _solveStreamWall() async {
    final wall = _cfWall;
    if (wall == null) return false;
    final ok = kStoreEdition
        ? null
        : await Navigator.of(context).push<bool>(
            MaterialPageRoute<bool>(
              builder: (_) => CloudflareSolverPage(
                baseUrl: wall.toString(),
                userAgent: kSozoUserAgent,
              ),
            ),
          );
    if (ok != true) return false;
    _cfSolved.add(wall.host);
    return true;
  }

  Future<void> _retry() async {
    // Read the position before the reload tears the controller down: a manual
    // retry is nearly always a mid-episode drop-out, and reloading from zero
    // would throw away however far the viewer had got. A live stream has no
    // meaningful position to come back to, so it starts at the edge.
    final keepPosition = _retryPosition;
    _stayPaused = false;
    if (_isLive) {
      _channel.reset();
      _lifetimeRetries = 0;
    }
    if (widget.args.isSerial) {
      await _loadEpisode(_episodeIndex, resumeAt: keepPosition);
    } else if (_videoUrl != null) {
      setState(() {
        _initializing = true;
        _stage = _LoadingStage.loading;
        _errorMessage = null;
        _errorRaw = null;
        _isCodecError = false;
      });
      final generation = await _disposeController();
      if (!mounted || generation != _mediaGeneration) return;
      if (_isLive && await _resolveChannelAgain(generation)) return;
      if (!mounted || generation != _mediaGeneration) return;
      await _initializeWith(
        intentGeneration: generation,
        // The url that PRODUCED the stream, not the stream — see
        // [_playSourceUrl]. Retrying with `_videoUrl` re-fed a sniffed file
        // back into the sniffer.
        url: _playSourceUrl ?? _videoUrl!,
        headers: _playSourceUrl != null ? _playSourceHeaders : _headers,
        type: _playSourceType,
        resumeAt: keepPosition,
      );
    }
  }

  Future<void> _loadThumbnails(ThumbnailsEntity? thumbnails) async {
    _thumbnailHeaders = thumbnails?.headers ?? const {};
    _thumbnailsFailed = false;
    if (thumbnails == null) {
      _thumbnailsKey = null;
      _vttThumbnails = const [];
      _storyboard = null;
      return;
    }
    if (thumbnails.isStoryboard) {
      final key = 'sb:${thumbnails.template}';
      if (key == _thumbnailsKey && _storyboard != null) return;
      _thumbnailsKey = key;
      _vttThumbnails = const [];
      _storyboard = thumbnails;
      return;
    }
    if (!thumbnails.isVtt) {
      _thumbnailsKey = null;
      _vttThumbnails = const [];
      _storyboard = null;
      return;
    }
    final url = thumbnails.url!;
    final key = 'vtt:$url';
    if (key == _thumbnailsKey && _vttThumbnails.isNotEmpty) return;
    _thumbnailsKey = key;
    _storyboard = null;
    try {
      final response = await ExternalDio.instance.get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: thumbnails.headers.isEmpty ? null : thumbnails.headers,
        ),
      );
      if (!mounted || key != _thumbnailsKey) return;
      final body = response.data;
      if (body != null && body.isNotEmpty) {
        final cues = await parseVttThumbnailTrack(body, url);
        if (!mounted || key != _thumbnailsKey) return;
        _vttThumbnails = cues;
        _plog('loaded ${_vttThumbnails.length} VTT thumbnails');
        _precacheSpriteSheets();
      }
    } catch (e) {
      _plog('VTT thumbnails load error: $e', level: LogLevel.warn);
      if (key == _thumbnailsKey) _vttThumbnails = const [];
    }
  }

  /// The first sheets, so the opening drag does not wait on the network.
  void _precacheSpriteSheets() {
    final sheets = _vttThumbnails.map((t) => t.imageUrl).toSet().take(2);
    for (final sheet in sheets) {
      // A sheet that never answers has no error to report, and the card would
      // sit on its skeleton with a working decoder right there.
      unawaited(
        precacheImage(
          NetworkImage(sheet, headers: _spriteHeaders),
          context,
          onError: (_, _) => _onThumbnailFailed(),
        ).timeout(const Duration(seconds: 8), onTimeout: _onThumbnailFailed),
      );
    }
  }

  /// A sprite sheet failed to load: stop trusting the source's thumbnails
  /// for this stream and let the decoder make the preview instead.
  void _onThumbnailFailed() {
    if (_thumbnailsFailed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _thumbnailsFailed) return;
      _plog(
        'thumbnail sprite failed; using decoded frames',
        level: LogLevel.warn,
      );
      setState(() => _thumbnailsFailed = true);
      _schedulePreviewWarm(_mediaGeneration);
    });
  }

  /// Starts filling the seek-preview grid once playback has settled.
  ///
  /// Three seconds in, not at once: the first seconds are when playback is
  /// fighting for bandwidth to fill its buffer, and a scrub that early is
  /// rare. Skipped when the source has a storyboard (its sprites already are
  /// the grid), for live streams, and for anything shorter than a minute.
  void _schedulePreviewWarm(int generation, {int waits = 0}) {
    _previewWarm?.cancel();
    // A server that hardly keeps up with the film has nothing to spare.
    if (_relayedUrl != null && !_playsDownload) return;
    bool sprites() =>
        (_vttThumbnails.isNotEmpty || _storyboard != null) &&
        !_thumbnailsFailed;
    if (sprites()) return;
    // Soon after playback settles: most scrubs come in the first minute.
    // On mobile data it waits longer, so the opening segments come first.
    _previewWarm = Timer(const Duration(seconds: 3), () async {
      if (!mounted || generation != _mediaGeneration) return;
      // A VTT is fetched while this waits; the grid would duplicate it.
      if (sprites()) return;
      if (!_canGeneratePreview || _isLive) return;
      final url = _videoUrl;
      final ms = _controller?.value.duration.inMilliseconds ?? 0;
      if (url == null) return;
      // The engine may not know the length yet on a slow stream. Asked once,
      // that episode went without a grid to the end.
      if (ms <= 0 && waits < 10) {
        _schedulePreviewWarm(generation, waits: waits + 1);
        return;
      }
      if (ms < 60000) return;
      // A download costs no data, whatever the phone is connected to.
      var metered = !_playsDownload;
      if (metered) {
        try {
          final c = await Connectivity().checkConnectivity();
          metered =
              !(c.contains(ConnectivityResult.wifi) ||
                  c.contains(ConnectivityResult.ethernet));
        } catch (_) {}
      }
      if (metered) await Future<void>.delayed(const Duration(seconds: 5));
      if (!mounted || generation != _mediaGeneration) return;
      FramePreviewService.warm(
        url: url,
        headers: _headers,
        durationMs: ms,
        hls: _isHls,
        metered: metered,
        cacheKey: _previewCacheKey,
        positionMs: _controller?.value.position.inMilliseconds ?? 0,
      );
      _plog('preview grid warming (${metered ? 'mobile data' : 'wifi'})');
    });
  }

  /// The episode, not the stream: stream addresses are signed and change,
  /// the frames of an episode do not. Null for a local file with no title
  /// behind it.
  String? get _previewCacheKey {
    final content = widget.args.contentUrl;
    if (content == null || content.isEmpty) return null;
    final ep =
        _window.current?.episode ?? widget.args.offlineEpisodeNumber ?? 0;
    return '${widget.args.provider}|$content|$ep|$_currentLang';
  }

  VttThumbnail? _thumbnailAt(Duration position) {
    final sb = _storyboard;
    if (sb != null && sb.isStoryboard) {
      final c = _controller;
      final durMs = c != null && c.value.isInitialized
          ? c.value.duration.inMilliseconds
          : 0;
      if (durMs <= 0) return null;
      final cols = sb.columns!;
      final rows = sb.rows!;
      final totalCells = cols * rows;
      final ratio = position.inMilliseconds / durMs;
      final idx = (ratio * totalCells).clamp(0, totalCells - 1).floor();
      final col = idx % cols;
      final row = idx ~/ cols;
      final cellW = (sb.width! / cols).round();
      final cellH = (sb.height! / rows).round();
      return VttThumbnail(
        start: Duration.zero,
        end: Duration.zero,
        imageUrl: sb.template!,
        x: col * cellW,
        y: row * cellH,
        w: cellW,
        h: cellH,
      );
    }
    // Bounds and `contains` are both re-checked against the hint inside
    // [vttCueIndexAt], so a stale index left over from the previous episode's
    // track cannot return the wrong picture and the field needs no resetting.
    final index = vttCueIndexAt(_vttThumbnails, position, hint: _lastVttIndex);
    if (index < 0) return null;
    _lastVttIndex = index;
    return _vttThumbnails[index];
  }
}
