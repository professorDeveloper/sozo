// ignore_for_file: invalid_use_of_protected_member
part of 'player_page.dart';

/// Opening and ending skipping, backed by AniSkip.
///
/// Gated on the provider's own category rather than on whether a match came
/// back. AniSkip is keyed on MyAnimeList, and the id lookup falls back to a
/// title search — hand that an Uzbek film and it will occasionally find *some*
/// anime with a similar name and start offering to skip ninety seconds of it.
/// Asking the provider whether this is an anime source at all is one cheap
/// check that removes the entire class of false match.
///
/// The button is the default and auto-skip is opt-in. These times are
/// crowd-sourced: a wrong one that jumps the viewer into the middle of the
/// episode is a much worse first impression than a button they chose not to
/// press. Once someone trusts it, the setting is there.
extension _PlayerAniSkip on _PlayerPageState {
  /// Anime, by whatever the provider's kind actually says.
  ///
  /// This asked only for the backend category `anime`. Every Aniyomi provider
  /// carries its ECOSYSTEM as its category — `aniyomi` — and Hive's category
  /// lookup only knows backend providers anyway, so it returns '' for any
  /// `an:` id. Intro and outro skip was therefore permanently off for the one
  /// ecosystem that is entirely anime.
  bool get _aniSkipEligible {
    final provider = widget.args.provider;
    if (provider.startsWith('an:')) return true;
    return _hive.providerCategory(provider) == 'anime';
  }

  /// Look up skip times for whatever is playing now.
  ///
  /// Called once the duration is known, because AniSkip uses episode length to
  /// reject submissions timed against a different cut.
  Future<void> _loadSkipTimes() async {
    if (!_aniSkipEligible || _isLive) return;
    final contentUrl = widget.args.contentUrl;
    if (contentUrl == null || contentUrl.isEmpty) return;

    final int episodeNumber;
    if (widget.args.isSerial) {
      if (_episodeIndex < 0 || _episodeIndex >= _episodes.length) {
        return;
      }
      episodeNumber = _episodes[_episodeIndex].episode;
    } else {
      // A film is episode 1 as far as AniSkip is concerned, the same way it is
      // for the trackers.
      episodeNumber = 1;
    }
    if (episodeNumber <= 0) return;

    final c = _controller;
    final length = c != null && c.value.isInitialized
        ? c.value.duration
        : Duration.zero;

    final intervals = await getIt<AniSkipService>().intervalsFor(
      provider: widget.args.provider,
      contentUrl: contentUrl,
      title: widget.args.title,
      episodeNumber: episodeNumber,
      episodeLength: length,
    );
    if (!mounted) return;
    setState(() {
      // load() drops the unusable ones, so nothing downstream has to remember
      // that a two-second interval is a bad submission rather than an opening.
      _skips.load(intervals);
      _activeSkip = null;
    });
  }

  /// Clear per-episode state. Called when the episode changes.
  void _resetSkipTimes() {
    _skips.clear();
    _activeSkip = null;
  }

  /// Decide whether a Skip offer belongs on screen at [position].
  ///
  /// Driven from the existing position listener rather than its own ticker:
  /// that listener already fires on every frame update the player receives, and
  /// a second timer would only be a second thing to keep in sync.
  void _updateActiveSkip(Duration position) {
    if (_skips.intervals.isEmpty) return;

    // Inside the interval, not already taken, not watched past — all three in
    // one place now, with fourteen tests over them.
    final active = _skips.offerAt(position);

    if (identical(active, _activeSkip)) return;
    if (active == null && _activeSkip == null) return;

    // A guest who may not seek waits for the host's skip to arrive.
    if (active != null &&
        _hive.autoSkipIntro &&
        !PartyRules.blocksLocalControl(
          inParty: _inParty,
          canControl: _canPartyControl,
          applyingRemote: _applyingRemote,
        )) {
      _takeSkip(active);
      return;
    }
    setState(() => _activeSkip = active);
  }

  /// Seek past [interval].
  ///
  /// Recorded in [_skipsTaken] so seeking back into the opening — to rewatch
  /// it, or because the viewer overshot — does not re-arm the same offer and,
  /// with auto-skip on, does not fight the viewer for control of the position.
  Future<void> _takeSkip(SkipInterval interval) async {
    _skips.take(interval);
    if (mounted) setState(() => _activeSkip = null);
    // Through _seekTo, so a party host's skip reaches the room.
    _seekTo(_skips.targetFor(interval));
  }

  /// The floating "Skip opening / Skip ending" button, or nothing.
  Widget _buildSkipButton() {
    final active = _activeSkip;
    if (active == null || !_controlsCanShowSkip) {
      return const SizedBox.shrink();
    }
    final label = active.type == 'ed'
        ? 'player.skip_ending'.tr()
        : 'player.skip_opening'.tr();
    // A remote with the controls hidden: OK takes it (see _onTvPlayerKey).
    final okHint = isTvPlatform && !_controlsVisible;
    return Positioned(
      right: 20,
      bottom: _controlsVisible ? 92 : 28,
      child: _tvRing(
        radius: 14,
        Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _takeSkip(active),
            child: MediaGlass(
              radius: 14,
              dim: Colors.black.withValues(alpha: 0.6),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (okHint)
                          Text(
                            'player.ok_to_skip'.tr(),
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.fast_forward_rounded,
                      color: AppColors.primaryLight,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Suppressed in the places a floating button would be wrong: picture-in-
  /// picture has no room for it, and a party guest skipping would desync the
  /// room rather than the episode.
  bool get _controlsCanShowSkip => !_isPip && !(_inParty && !_isPartyHost);
}

/// Switching to a source that still works.
///
/// Lives beside the player rather than inside [AlternateSourceService] because
/// only the player knows what is currently on screen: which episode number the
/// viewer had reached, and that leaving means replacing this route rather than
/// stacking another player on top of it.
extension _PlayerAlternateSources on _PlayerPageState {
  /// The episode number to look for on the other source, or null for a film.
  /// The episode playing as S2E1, when this source lists seasons.
  SeasonEpisode? get _currentSeasonEpisode {
    if (!widget.args.isSerial) return null;
    if (_episodeIndex < 0 || _episodeIndex >= _episodes.length) return null;
    final e = _episodes[_episodeIndex];
    final season = e.season;
    if (season == null) return null;
    return (season: season, number: e.numberInSeason ?? e.episode);
  }

  int? get _currentEpisodeNumber {
    if (!widget.args.isSerial) return null;
    if (_episodeIndex < 0 || _episodeIndex >= _episodes.length) {
      return null;
    }
    final n = _episodes[_episodeIndex].episode;
    return n > 0 ? n : null;
  }

  /// Offers the same title on another provider.
  ///
  /// Reached two ways, and the difference is [keepPosition]. From the error
  /// view there is nothing to resume to. From the settings sheet the viewer is
  /// part-way through and switching *because* this source is struggling — so
  /// the position travels with them and the episode picks up where it was,
  /// which is what makes switching worth doing instead of going back.
  Future<void> _openAlternateSources({
    bool keepPosition = false,
    bool auto = false,
  }) async {
    if (kStoreEdition) return;
    final controller = _controller;
    final resumeAt = auto
        ? _reachedPosition
        : keepPosition && controller != null && controller.value.isInitialized
        ? controller.value.position
        : Duration.zero;
    final failover = SourceFailover.instance;
    final title = widget.args.title;

    final args = await AlternateSourceSheet.show(
      context,
      title: widget.args.title,
      year: widget.args.year,
      provider: widget.args.provider,
      category: _hive.providerCategory(widget.args.provider),
      episodeNumber: _currentEpisodeNumber,
      seasonEpisode: _currentSeasonEpisode,
      resumeAt: resumeAt,
      auto: auto,
      skip: auto
          ? failover.failedFor(title, _currentEpisodeNumber)
          : const {},
    );
    if (args == null || !mounted) return;
    if (auto) failover.moved(title, _currentEpisodeNumber, args.title);
    // pushReplacement, not push. Either the player being left is showing an
    // error and has nothing to come back to, or it is the source the viewer
    // just chose to abandon — stacking a second one would leave the discarded
    // screen behind the working one for the back button to land on.
    context.pushReplacement('/player', extra: args);
  }

  /// How far this got, or where it was meant to start when it never did.
  Duration get _reachedPosition {
    final value = _controller?.value;
    final start = widget.args.resumePosition;
    if (value == null || !value.isInitialized) return start;
    return value.position > start ? value.position : start;
  }

  bool get _failoverOffered {
    final key = '$_episodeIndex|$_mediaGeneration|$_errorMessage';
    if (key != _failoverKey) {
      _failoverKey = key;
      _failoverOffer = _worthMoving();
    }
    return _failoverOffer;
  }

  /// Only where another source is the answer. A party shares one stream, a
  /// download has no other source, and a Cloudflare page or a codec this
  /// phone can still try another way each have their own button.
  bool _worthMoving() {
    final url = _videoUrl ?? '';
    if (kStoreEdition) return false;
    if (_isLive || _inParty || widget.args.title.trim().isEmpty) return false;
    if (url.startsWith('/') || url.startsWith('file:')) return false;
    if (_canTryMpv || _cfWall != null) return false;
    if (isCloudflareError(_errorRaw ?? _errorMessage)) return false;
    if (_errorMessage == 'player.auto_switch_stopped'.tr()) return false;
    final failover = SourceFailover.instance;
    final title = widget.args.title;
    if (_reachedPosition - widget.args.resumePosition >
        const Duration(minutes: 1)) {
      failover.played(title, _currentEpisodeNumber);
    }
    return failover.shouldMove(
      title,
      _currentEpisodeNumber,
      widget.args.provider,
    );
  }

  void _moveToAnotherSource() {
    if (!mounted || _errorMessage == null) return;
    setState(() => _failoverOffer = false);
    _openAlternateSources(auto: true);
  }

  void _declineFailover() {
    SourceFailover.instance.decline(widget.args.title, _currentEpisodeNumber);
    setState(() => _failoverOffer = false);
  }
}
