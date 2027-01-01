// ignore_for_file: invalid_use_of_protected_member
part of 'player_page.dart';

/// Which bar draws the Lock button, given where the viewer filed it.
///
/// Orientation is the one thing [PlayerControlsLayout] cannot express: it
/// stores a single arrangement and the device turns underneath it. Lock is the
/// one control whose right home depends on which way the phone is held, so it
/// is resolved here, at build time, and the stored slot is never rewritten —
/// turning back to portrait has to give the viewer their arrangement intact.
///
/// In landscape it goes up top, with the other things you do to the SESSION
/// rather than to what is playing. Down beside the seek bar it sat among the
/// speed and the quality, which is where you look when you want to change the
/// picture, not when you want the screen to stop responding.
///
/// Three things this must not do, each of which is a bug someone has already
/// filed once:
///
///   * **Hoist a lock the viewer hid.** Hiding is a decision, not an absence.
///   * **Hoist onto a full bar.** The top bar's overflow is a `FittedBox`, so a
///     seventh button does not wrap — it shrinks all seven past the point where
///     they can be hit. See [PlayerControlsLayout.topBarCapacity]. A lock still
///     reachable at the bottom beats a top bar nobody can aim at.
///   * **Draw it in portrait at all.** The only way out of the lock overlay is
///     a tap target a D-pad cannot reach, which is why the button has always
///     been landscape-only; that reasoning is unchanged by moving it.
PlayerControlSlot resolvedLockSlot({
  required PlayerControlSlot stored,
  required bool portrait,
  required int topBarCount,
}) {
  if (portrait) return PlayerControlSlot.hidden;
  if (stored != PlayerControlSlot.bottomLeft &&
      stored != PlayerControlSlot.bottomRight) {
    return stored;
  }
  return topBarCount >= PlayerControlsLayout.landscapeTopBarCapacity
      ? stored
      : PlayerControlSlot.topBar;
}

/// The bottom-row controls that move up to the top bar on a landscape phone,
/// in the order they go.
///
/// The split is by what a control is ABOUT. The bottom row sits against the
/// seek bar and answers "what am I watching" — speed, server, quality, fit,
/// subtitles, episodes — and every one of those is a thing you change about
/// the thing playing. These five answer "what is this session doing": lock the
/// screen, throw it at a television, shrink it into a corner, stop it in an
/// hour, watch it with somebody. They were all in the same row, eleven wide,
/// and a landscape phone has a top bar with room to spare.
///
/// Ordered by how often the hand reaches for them, because when the bar is
/// nearly full only the first few move.
const List<String> kLandscapeHoistOrder = ['cast', 'pip', 'sleep', 'party'];

/// As many of [candidates] as the top bar can take, in order.
///
/// [topBarRendered] is the number of controls the top bar is ACTUALLY drawing,
/// not the number of ids stored in it: a film stores `episodes` up there and
/// draws nothing for it, and counting the id refused a hoist the bar had room
/// for. See the affordance/layout distinction in [PlayerControlsLayout].
List<String> landscapeHoists({
  required List<String> candidates,
  required int topBarRendered,
}) {
  final room = PlayerControlsLayout.landscapeTopBarCapacity - topBarRendered;
  if (room <= 0) return const [];
  return candidates.take(room).toList(growable: false);
}

/// Which of the two kinds of seek a surface is asking for.
///
/// The only thing [_PlayerControls._issueSeek] cannot work out for itself: a
/// broadcast accepts exactly one seek — `Go live`, which asks for the very end
/// of the DVR window — and refuses every relative step, so the live rule has
/// to be told whether it is looking at a destination or at an offset.
enum _SeekSource { absolute, relative }

extension _PlayerControls on _PlayerPageState {
  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) {
      // Showing the controls un-registers the long press (it is what frees the
      // seek bar's drag), so a boost that is still held would never be handed
      // its end callback and the rate would stay at 2x with the badge up. The
      // release is idempotent, so calling it on every show costs nothing.
      _releaseSpeedBoost();
      _controlsAnimation.forward();
      _scheduleHide();
    } else {
      _controlsAnimation.reverse();
      _hideTimer?.cancel();
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (isDesktopPlatform) {
      _idle.poke();
      return;
    }
    // A remote takes longer to aim than a finger, so TV gets a longer grace
    // period before the overlay disappears out from under the cursor.
    _hideTimer = Timer(Duration(seconds: isTvPlatform ? 7 : 4), () {
      if (!mounted) return;
      final c = _controller;
      if (c != null && c.value.isPlaying && _panel == _SidePanel.none) {
        // Never hide the overlay while a D-pad scrub is still pending — the
        // thumb the viewer is aiming with would vanish.
        if (isTvPlatform && _sliderDragValue.value != null) {
          _scheduleHide();
          return;
        }
        // A sheet or dialog over the player is not idleness: the timer used to
        // run out behind it, so choosing a speed or a subtitle track dropped
        // the viewer back onto a bare picture with no controls. Wait out the
        // sheet and start the grace period again once the player is on top.
        if (ModalRoute.of(context)?.isCurrent == false) {
          _scheduleHide();
          return;
        }
        setState(() => _controlsVisible = false);
        _controlsAnimation.reverse();
        // ExcludeFocus is about to drop whatever was focused; take focus back
        // to the root so key events keep reaching _onTvPlayerKey.
        _tvHandOffFocusToRoot();
      }
    });
  }

  void _togglePlay() {
    if (_partyBlockLocal()) return;
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final wasPlaying = c.value.isPlaying;
    _stayPaused = wasPlaying;
    if (wasPlaying) {
      c.pause();
      if (isDesktopPlatform) _revealControlsForHover();
    } else {
      c.play();
      _scheduleHide();
    }
    _partyEmit(
      wasPlaying ? 'pause' : 'play',
      positionSec: c.value.position.inMilliseconds / 1000.0,
    );
  }

  /// The loudest the desktop slider goes: 150% on mpv, 100% otherwise.
  double get _maxVolume =>
      isDesktopPlatform ? (_controller?.maxVolume ?? 1.0) : 1.0;

  void _setPlayerVolume(double v) {
    if (isDesktopPlatform) {
      _setDesktopVolume(_desktopVolume.withLevel(v, max: _maxVolume));
      return;
    }
    final clamped = v.clamp(0.0, 1.0);
    setState(() => _volume = clamped);
    unawaited(_setSystemVolume(clamped));
    _scheduleHide();
  }

  void _toggleMute() {
    if (isDesktopPlatform) {
      _setDesktopVolume(_desktopVolume.toggleMute());
      return;
    }
    if (_volume > 0.001) {
      _volumeBeforeMute = _volume;
      _setPlayerVolume(0);
    } else {
      _setPlayerVolume(_volumeBeforeMute <= 0.001 ? 1.0 : _volumeBeforeMute);
    }
  }

  void _setDesktopVolume(DesktopVolume next) {
    _desktopVolumeNote.value = next;
    _volume = next.applied;
    final c = _controller;
    if (c != null) unawaited(next.applyTo(c.setVolume, max: c.maxVolume));
    _saveVolumeSoon();
    _scheduleHide();
  }

  /// Where the playhead is going, which is not always where it is.
  ///
  /// Between a [PlayerController.seekTo] and the moment the engine confirms
  /// it, `value.position` is either an optimistic guess (libmpv, which is told
  /// where it is heading) or the pre-seek playhead still being polled every
  /// 100 ms (AVPlayer, which keeps answering with where it is). Anything that
  /// steps FROM the playhead has to read the intent first: stepping from the
  /// stale value is why a burst of three double taps on an iPhone moved ten
  /// seconds forward instead of thirty.
  Duration get _seekBase {
    final c = _controller;
    if (c == null) return Duration.zero;
    return c.pendingSeekTarget ?? c.value.position;
  }

  /// Asks the engine for [target], or refuses, and says which it did.
  ///
  /// Six surfaces can seek — the bar, the swipe scrub, the ±10 s double tap,
  /// the D-pad, the notification and the PiP buttons — and each used to
  /// repeat its own subset of these gates; the swipe and the double tap
  /// repeated none of them. The return value is the part that matters to the
  /// bar: it pinned its thumb on the line after the call whether or not the
  /// call had done anything, so a guest in a watch party watched the thumb sit
  /// on a position nobody was seeking to and then snap back a second later.
  bool _issueSeek(Duration target, {required _SeekSource source}) {
    if (_partyBlockLocal()) return false;
    final c = _controller;
    if (c == null || !c.value.isInitialized) return false;
    if (_isLive) {
      // There is nothing to skip forward into on a broadcast, and skipping
      // back lands outside the DVR window on most channels — the stream
      // stalls and the viewer's only way out is to leave and come back. The
      // double-tap gesture reaches here too, which is how a stray tap used to
      // kill a channel. `Go live` is the one seek a broadcast accepts, and it
      // asks for the very end; anything else is a scrub bar that should not
      // have been reachable.
      if (source == _SeekSource.relative) return false;
      if (target < c.value.duration) return false;
    }
    final clamped = _clampToMedia(target, c.value.duration);
    _stallWatch.noteSeek(_now);
    _frameDrops.restart();
    c.seekTo(clamped);
    // A server that cannot seek leaves the place where it was.
    if (!_isLive && !c.seekRefused.value) {
      _noteMoved(clamped);
      _startedOver = clamped <= Duration.zero;
    }
    _scheduleHide();
    if (!_isLive) {
      _partyEmit('seek', positionSec: clamped.inMilliseconds / 1000.0);
    }
    return true;
  }

  /// The same clamp both backends apply inside `seekTo`, repeated here because
  /// the party broadcast and the next relative step have to agree with the
  /// engine rather than with the raw request — a double tap near either end
  /// used to send peers a position past the end of the file and then step
  /// again from it. A duration of zero means the length is not known yet, and
  /// then only the lower bound can be applied.
  static Duration _clampToMedia(Duration position, Duration duration) {
    if (position < Duration.zero) return Duration.zero;
    if (duration > Duration.zero && position > duration) return duration;
    return position;
  }

  void _seekRelative(Duration delta) =>
      _issueSeek(_seekBase + delta, source: _SeekSource.relative);

  void _seekTo(Duration position) =>
      _issueSeek(position, source: _SeekSource.absolute);

  void _exit() {
    if (isTvPlatform && !_tvPopAllowed) {
      // The TV PopScope blocks pops so BACK can be interpreted; unlatch it for
      // one frame so this deliberate exit gets through. Routing every existing
      // caller (back button, error overlay, Escape) through here means none of
      // them need to know about the guard.
      setState(() => _tvPopAllowed = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _exit();
      });
      return;
    }
    // In the corner there is no route of this page's to pop: the page under
    // the corner player belongs to the viewer, not to the player.
    if (_docked) {
      _closeDock();
      return;
    }
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/main');
    }
  }

  void _openPanel(_SidePanel panel) {
    if (isTvPlatform) {
      // Start a long episode list near the episode being watched. The rows are
      // built lazily, so autofocus alone cannot reach item 80 of 120 — the
      // offset is an estimate that puts the active row on screen, and D-pad
      // traversal (with Flutter's built-in ensureVisible) corrects from there.
      final previous = _tvPanelScroll;
      _tvPanelScroll = ScrollController(
        initialScrollOffset: panel == _SidePanel.episodes
            ? (_episodeIndex - 2).clamp(0, 1 << 20) * _kTvEpisodeRowEstimate
            : 0,
      );
      if (previous != null) {
        // Switching panels rebuilds the list this frame; the old controller is
        // still attached until then.
        WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
      }
    }
    setState(() {
      _panel = panel;
      _controlsVisible = true;
    });
    _controlsAnimation.forward();
    _hideTimer?.cancel();
    if (isTvPlatform) {
      // Post-frame: the panel's rows do not exist yet during this build, so
      // there is nothing to focus until it has been laid out. An `autofocus`
      // row (the active quality/episode) claims focus first and this becomes a
      // no-op — which is the order we want.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _panel == _SidePanel.none) return;
        if (_tvPanelFocus.focusedChild == null) _tvPanelFocus.nextFocus();
      });
    }
  }

  void _closePanel() {
    setState(() => _panel = _SidePanel.none);
    // Give the remote back to the player controls; otherwise focus dies with
    // the unmounted panel and the next D-pad press has nowhere to go.
    if (isTvPlatform) _tvRootFocus.requestFocus();
    _scheduleHide();
  }

  Future<void> _setSpeed(double speed) async {
    if (_partyBlockLocal()) return;
    setState(() => _playbackSpeed = speed);
    // Not in a party, where the speed is the room's.
    if (!_inParty) {
      unawaited(
        _titlePrefs.rememberSpeed(
          widget.args.provider,
          widget.args.contentUrl ?? '',
          speed,
        ),
      );
      if (isDesktopPlatform && !_hive.isIncognito) {
        unawaited(_hive.saveDefaultPlaybackSpeed(speed));
      }
    }
    await _controller?.setPlaybackSpeed(speed);
    _partyEmit('rate', rate: speed);
  }

  void _setFit(_PlayerFit fit) {
    setState(() => _fit = fit);
  }

  /// The values the speed button steps through, in the order a thumb wants
  /// them: normal first, then faster, and the slow ones last.
  static const List<double> _kSpeedCycle = [1.0, 1.25, 1.5, 2.0, 0.75, 0.5];

  /// One step up the speed ladder, wrapping.
  ///
  /// Tapping this used to open a full sheet over the video — in landscape,
  /// over the thing you are watching — to choose from six values, when what
  /// almost every tap means is "a bit faster". Now the tap takes the step and a
  /// toast says where it landed; a long press still opens the list for jumping
  /// straight to 2x.
  Future<void> _cycleSpeed() async {
    final i = _kSpeedCycle.indexWhere((s) => (s - _playbackSpeed).abs() < 0.01);
    final next = _kSpeedCycle[(i < 0 ? 0 : i + 1) % _kSpeedCycle.length];
    await _setSpeed(next);
    if (!mounted) return;
    _toast(
      'player.speed_now'.tr(args: [_speedLabel(next)]),
      icon: Icons.speed_rounded,
    );
  }

  String _speedLabel(double s) => s == 1.0
      ? '1x'
      : '${s.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')}x';

  /// The next fill mode, wrapping. Three of them, so stepping is the whole
  /// interaction and the sheet was pure overhead.
  /// [toast] is off when the caller already shows the new value — the
  /// settings row does, right where the finger is, and a snackbar on top of
  /// the sheet that is showing it is one message too many.
  void _cycleFit({bool toast = true, int step = 1}) {
    final count = _PlayerFit.values.length;
    final next = _PlayerFit.values[(_fit.index + step + count) % count];
    _setFit(next);
    if (toast) _toast(_fitLabel(next), icon: _fitIcon(next));
  }

  /// A glyph per fit, so the control reports its own state.
  ///
  /// The button used to wear one icon whatever the mode was, which is why the
  /// mode needed a sheet to be legible at all. Three distinct glyphs mean the
  /// bar itself says which one is on, and tapping through them is the whole
  /// interaction.
  static IconData _fitIcon(_PlayerFit fit) => switch (fit) {
    _PlayerFit.contain => Icons.aspect_ratio_rounded,
    _PlayerFit.cover => Icons.crop_free_rounded,
    _PlayerFit.fill => Icons.fit_screen_rounded,
  };

  /// AVKit's own pair for fit and zoom, and the stretch arrows for fill.
  static String _fitSymbol(_PlayerFit fit) => switch (fit) {
    _PlayerFit.contain => 'aspectratio',
    _PlayerFit.cover => 'arrow.up.left.and.arrow.down.right',
    _PlayerFit.fill => 'rectangle.arrowtriangle.2.outward',
  };

  String _fitLabel(_PlayerFit fit) {
    switch (fit) {
      case _PlayerFit.contain:
        return 'player.fit_original'.tr();
      case _PlayerFit.cover:
        return 'player.fit_fill'.tr();
      case _PlayerFit.fill:
        return 'player.fit_stretch'.tr();
    }
  }

  /// "Title · Episode 5", for a support request about what is playing.
  String get _supportContentLabel {
    final eps = widget.args.episodes;
    if (_episodeIndex >= 0 && _episodeIndex < eps.length) {
      return '${widget.args.title} · ${eps[_episodeIndex].label}';
    }
    return widget.args.title;
  }

  /// Whether the seek bar can show a frame it made itself.
  ///
  /// Every stream but two: a live broadcast, where there is nothing ahead to
  /// preview, and a torrent. Scrub previews open a SECOND reader on the same
  /// URL and seek it around — exactly the access pattern a torrent stream
  /// cannot serve. The torrent server hands out one sequential reader with a
  /// read-ahead buffer in front of it; a second one seeking backwards and
  /// forwards thrashes that buffer, starves the player, and on a real device
  /// took the whole process down mid-episode.
  ///
  /// HLS on Android goes to Media3's frame extractor, a progressive file to
  /// the platform retriever. Two cases have no decoder here and are left
  /// out rather than drawing a skeleton that never fills: HLS on iOS, which
  /// AVAssetImageGenerator cannot read, and DASH anywhere. Downloads are
  /// included: a local file is the cheapest preview there is.
  bool get _canGeneratePreview =>
      FramePreviewService.isSupported &&
      _videoUrl != null &&
      !_isLive &&
      !_isDash &&
      !_isEncrypted &&
      TorrentStreamUrl.parse(_videoUrl) == null;

  Widget _buildCompactStatus() {
    if (_phoneDocked) return _buildPhoneDockStatus();
    final error = _errorMessage;
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: error == null
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
                ),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 48),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: Colors.white70,
                        size: 22,
                      ),
                      const SizedBox(height: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: Text(
                          error,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  /// The raw failure, when it says more than the headline.
  String? get _errorDetail {
    final raw = _errorRaw?.trim();
    if (raw == null || raw.isEmpty || raw == _errorMessage) return null;
    return raw;
  }

  /// Offered once the native engine on Android could not decode the stream.
  bool get _canTryMpv =>
      _isCodecError &&
      defaultTargetPlatform == TargetPlatform.android &&
      !isAndroidEmulator &&
      !_mpvForSession &&
      _onPlatformPlayer &&
      !_isDash &&
      (_playSourceUrl ?? _videoUrl) != null;

  Widget _buildErrorView() {
    final guest = _inParty && !_isPartyHost;
    final detail = _errorDetail;
    final buttons = <Widget>[
      _PlayerGlassButton(
        onPressed: _retry,
        // Without this the error screen opens with nothing focused, so the
        // remote has no landing spot and reads as frozen.
        autofocus: isTvPlatform,
        primary: true,
        icon: Icons.refresh_rounded,
        label: 'general.try_again'.tr(),
      ),
      if (_externalLinks case final links? when _errorRaw == links.message)
        _PlayerGlassButton(
          onPressed: () => showExternalLinksSheet(context, found: links),
          icon: Icons.open_in_new_rounded,
          label: 'stremio.external_open'.tr(),
        ),
      if (_canTryMpv)
        _PlayerGlassButton(
          onPressed: _tryWithMpv,
          icon: Icons.memory_rounded,
          label: 'player.try_mpv'.tr(),
        ),
      if (_isCodecError && _videoUrl != null)
        _PlayerGlassButton(
          onPressed: () => launchUrl(
            Uri.parse(_publicUrl!),
            mode: LaunchMode.externalApplication,
          ),
          icon: Icons.open_in_browser_rounded,
          label: 'player.play_in_browser'.tr(),
        ),
      // The mirrors this source already has come before other sources: a
      // title on four servers where only one failed needs a server, not a
      // search across every provider.
      if (_affordances.hasServers && !guest)
        _PlayerGlassButton(
          onPressed: _openServerSheet,
          icon: Icons.dns_rounded,
          label: 'player.change_server'.tr(),
        ),
      if (!_isLive && !guest && !kStoreEdition)
        _PlayerGlassButton(
          onPressed: _openAlternateSources,
          icon: Icons.swap_horiz_rounded,
          label: 'player.alt_sources'.tr(),
        ),
      // Tested against the RAW failure, not the translated one.
      if (!kStoreEdition &&
          (_cfWall != null || isCloudflareError(_errorRaw ?? _errorMessage)))
        _PlayerGlassButton(
          onPressed: () async {
            final ok = _cfWall != null
                ? await _solveStreamWall()
                : await requestCloudflareSolve(context, widget.args.provider);
            if (ok && mounted) _retry();
          },
          icon: Icons.shield_outlined,
          label: 'cloudflare.solve'.tr(),
        ),
    ];
    final links = <Widget>[
      TextButton.icon(
        onPressed: () => context.push(
          '/support/new',
          extra: SupportRequestArgs(
            category: SupportCategory.playback,
            provider: widget.args.provider,
            content: _supportContentLabel,
            screen: 'player',
          ),
        ),
        style: TextButton.styleFrom(foregroundColor: Colors.white60),
        icon: const Icon(Icons.support_agent_rounded, size: 18),
        label: Text('support.contact_support'.tr()),
      ),
      TextButton.icon(
        onPressed: () => LogViewerSheet.show(context),
        style: TextButton.styleFrom(foregroundColor: Colors.white60),
        icon: const Icon(Icons.bug_report_outlined, size: 18),
        label: Text('player.view_logs'.tr()),
      ),
    ];
    return ColoredBox(
      color: Colors.black,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            // The largest phone on its side is 420 inside the safe area.
            final compact = box.maxHeight < 500;
            final headline = Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  color: Colors.white70,
                  size: compact ? 32 : 48,
                ),
                SizedBox(height: compact ? 8 : 12),
                Text(
                  _errorMessage!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (detail != null) _buildErrorDetails(detail),
                if (_failoverOffered) ...[
                  const SizedBox(height: 12),
                  SourceFailoverCountdown(
                    key: ValueKey(_failoverKey),
                    onElapsed: _moveToAnotherSource,
                    onCancel: _declineFailover,
                  ),
                ],
              ],
            );
            final Widget body;
            if (compact) {
              body = Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: headline),
                  const SizedBox(width: 24),
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [...buttons, ...links],
                    ),
                  ),
                ],
              );
            } else {
              body = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  headline,
                  const SizedBox(height: 16),
                  for (final b in buttons) ...[b, const SizedBox(height: 10)],
                  ...links,
                ],
              );
            }
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 24 : 32,
                vertical: 16,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight - 32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: compact ? 760 : 420),
                    child: body,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildErrorDetails(String detail) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            onPressed: () =>
                setState(() => _errorDetailsOpen = !_errorDetailsOpen),
            style: TextButton.styleFrom(
              foregroundColor: Colors.white54,
              visualDensity: VisualDensity.compact,
              textStyle: const TextStyle(fontSize: 12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('player.fault.details'.tr()),
                Icon(
                  _errorDetailsOpen
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 16,
                ),
              ],
            ),
          ),
          if (_errorDetailsOpen)
            SelectableText(
              detail,
              textAlign: TextAlign.center,
              maxLines: 6,
              // white38 on the black error card is 3.4:1, under AA for text
              // this small; white70 reads it at 10:1.
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
        ],
      ),
    );
  }

  Widget _buildVideoLayer() {
    // The small player has no room for the loading card or the error card,
    // whose buttons alone are taller than the corner box. A spinner, or the
    // reason in a line or two; Try again and the other sources are one click
    // away in the full player.
    if (_compact && (_initializing || _errorMessage != null) ||
        _phoneDocked && _pluginRequired != null) {
      return _buildCompactStatus();
    }
    if (_initializing) {
      final loading = _LoadingOverlay(
        stage: _stage,
        title: _episodeTitle(),
        serverSwitch: _serverSwitch,
        onStopSwitch: _stopAutoSwitch,
        stopFocus: _tvStopSwitchFocus,
      );
      if (isDesktopPlatform) {
        return DesktopLoadingStill(
          imageUrl: widget.args.thumbnail,
          child: loading,
        );
      }
      return ColoredBox(color: Colors.black, child: loading);
    }
    final pluginCap = _pluginRequired;
    if (pluginCap != null) {
      // A party:content identity this device cannot resolve (missing on-device
      // plugin). Show the actionable install view — not a generic error — and
      // let the guest back out to the lobby to retry after installing.
      return ColoredBox(
        color: Colors.black,
        child: PartyPluginRequiredView(
          provider: _partyState.room?.content?.provider ?? widget.args.provider,
          installTarget: pluginCap.installTarget,
          onBack: () => Navigator.of(context).maybePop(),
        ),
      );
    }
    if (_errorMessage != null) return _buildErrorView();
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      if (isDesktopPlatform) {
        return DesktopLoadingStill(imageUrl: widget.args.thumbnail);
      }
      return const ColoredBox(color: Colors.black);
    }
    return RepaintBoundary(
      child: ColoredBox(
        color: Colors.black,
        // Clipped, so a zoomed frame stays inside the video box and never
        // paints under the controls or the subtitles.
        child: ClipRect(
          // The builder wraps the transform and nothing else, so a pinch
          // rebuilds one widget per pointer sample instead of the whole page.
          // The video itself is handed in as `child`: it must survive the
          // rebuilds untouched, since recreating it would tear down the
          // texture and restart the picture mid-gesture.
          child: ValueListenableBuilder<double>(
            valueListenable: _videoZoom,
            child: _FittedVideo(controller: c, fit: _fit),
            builder: (_, zoom, video) => Transform.scale(
              scale: zoom,
              // Only while zoomed. With ANY filterQuality, RenderTransform
              // paints through an ImageFilterLayer even at scale 1.0 (its
              // identity shortcut is taken only when filterQuality is null),
              // so the whole video texture went through an offscreen pass and
              // a resample on every frame the screen drew.
              filterQuality: zoom == _kMinZoom ? null : FilterQuality.medium,
              child: video,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSpeedBoostBadge() {
    // Clears the status bar / cutout: in portrait the badge landed under it.
    final topInset = MediaQuery.paddingOf(context).top;
    return ValueListenableBuilder<bool>(
      valueListenable: _speedBoost,
      builder: (_, active, _) {
        return AnimatedPositioned(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          top: active ? topInset + 24 : -80,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 180),
              opacity: active ? 1 : 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.fast_forward_rounded,
                        color: Colors.white,
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'player.speed_2x'.tr(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildScrubOverlay() {
    return ValueListenableBuilder<_ScrubState?>(
      valueListenable: _scrub,
      builder: (_, state, _) {
        if (state == null) return const SizedBox.shrink();
        final preview = state.previewPosition();
        final isForward = preview >= state.baseline;
        // Minutes as minutes: the swipe reaches far now, and "+734s" is not
        // a number anyone reads at a glance.
        final delta = _signedDelta(preview, state.baseline);
        final frameAt = _previewBucket(preview);
        return IgnorePointer(
          // Its own layer: this card moves with the finger, and without a
          // boundary a 120 Hz swipe repainted the whole overlay stack and the
          // video behind it. The seek row already has one; these three
          // pointer-rate overlays did not.
          child: RepaintBoundary(
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_previewImage(
                          frameAt,
                          240,
                          240 / _previewAspect,
                          prefetch: true,
                        )
                        case final frame?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Stack(
                          children: [
                            frame,
                            if (_segmentAt(frameAt) case final segment?)
                              Positioned(
                                left: 8,
                                top: 8,
                                child: _SegmentTag(segment),
                              ),
                          ],
                        ),
                      ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isForward
                              ? Icons.fast_forward_rounded
                              : Icons.fast_rewind_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          state.cancels || delta.isEmpty
                              ? 'player.scrub_release_cancel'.tr()
                              : delta,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_formatDuration(preview)} / ${_formatDuration(state.duration)}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Encrypted: the frame decoders get no licence and can show nothing.
  bool get _isEncrypted =>
      _currentSourceIndex >= 0 &&
      _currentSourceIndex < _videoSources.length &&
      _videoSources[_currentSourceIndex].drm != null;

  /// What the sprite sheets are requested with. Sources send their thumbnail
  /// VTT without headers of its own, while the sheets sit on the stream's
  /// header-gated host: so the source's own headers when it gave none.
  Map<String, String>? get _spriteHeaders {
    if (_thumbnailHeaders.isNotEmpty) return _thumbnailHeaders;
    final source =
        _currentSourceIndex >= 0 && _currentSourceIndex < _videoSources.length
        ? _videoSources[_currentSourceIndex].headers
        : const <String, String>{};
    final merged = source.isNotEmpty ? source : _headers;
    return merged.isEmpty ? null : merged;
  }

  Widget _buildThumbnailImage(
    VttThumbnail thumb, {
    double displayWidth = 160,
    double displayHeight = 90,
  }) {
    if (thumb.hasSprite) {
      final sx = displayWidth / thumb.w;
      final sy = displayHeight / thumb.h;
      return SizedBox(
        width: displayWidth,
        height: displayHeight,
        child: ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            maxWidth: double.infinity,
            maxHeight: double.infinity,
            child: Transform(
              transform: Matrix4.diagonal3Values(sx, sy, 1.0)
                ..setTranslationRaw(-thumb.x * sx, -thumb.y * sy, 0.0),
              child: Image.network(
                thumb.imageUrl,
                headers: _spriteHeaders,
                filterQuality: FilterQuality.low,
                gaplessPlayback: true,
                frameBuilder: (_, child, frame, wasSync) =>
                    frame == null && !wasSync
                    ? SizedBox(
                        width: displayWidth / sx,
                        height: displayHeight / sy,
                        child: const _PreviewSkeleton(),
                      )
                    : child,
                errorBuilder: (_, _, _) {
                  _onThumbnailFailed();
                  return SizedBox(width: displayWidth, height: displayHeight);
                },
              ),
            ),
          ),
        ),
      );
    }

    return Image.network(
      thumb.imageUrl,
      headers: _spriteHeaders,
      width: displayWidth,
      height: displayHeight,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.low,
      gaplessPlayback: true,
      frameBuilder: (_, child, frame, wasSync) => frame == null && !wasSync
          ? SizedBox(
              width: displayWidth,
              height: displayHeight,
              child: const _PreviewSkeleton(),
            )
          : child,
      errorBuilder: (_, _, _) {
        _onThumbnailFailed();
        return SizedBox(width: displayWidth, height: displayHeight);
      },
    );
  }

  Widget _buildSeekRipple() {
    // In landscape the display cutout sits on one of the two edges this pill
    // lands on, and the pill was half hidden under it.
    final insets = MediaQuery.paddingOf(context);
    return ValueListenableBuilder<({int dir, int secs})>(
      valueListenable: _seekRipple,
      builder: (_, burst, _) {
        if (burst.dir == 0) return const SizedBox.shrink();
        return IgnorePointer(
          // Its own layer: the pill fades on the ripple controller's clock
          // while the video keeps drawing behind it, and without a boundary
          // every frame of that fade repainted the whole overlay layer.
          child: RepaintBoundary(
            child: Align(
              alignment: burst.dir < 0
                  ? Alignment.centerLeft
                  : Alignment.centerRight,
              child: AnimatedBuilder(
                animation: _seekRippleController,
                builder: (_, _) {
                  final t = _seekRippleController.value;
                  return Opacity(
                    opacity: 1 - (t * 0.3),
                    child: Container(
                      margin: EdgeInsets.only(
                        left: 24 + insets.left,
                        right: 24 + insets.right,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            burst.dir < 0
                                ? Icons.fast_rewind_rounded
                                : Icons.fast_forward_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'profile.seconds_short'.tr(args: ['${burst.secs}']),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSwipeIndicator() {
    // In landscape the display cutout is on one of these two edges.
    final insets = MediaQuery.paddingOf(context);
    return ValueListenableBuilder<_SwipeIndicator?>(
      valueListenable: _swipeIndicator,
      builder: (_, indicator, _) {
        if (indicator == null) return const SizedBox.shrink();
        // Zoom is a scale factor over the whole picture, so it belongs in the
        // middle as a number — not on an edge as a 0-1 bar like the two
        // level controls.
        if (indicator.type == _SwipeType.zoom) {
          return Positioned.fill(
            child: IgnorePointer(
              // Its own layer: the number changes on every sample of a pinch.
              child: RepaintBoundary(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.zoom_out_map_rounded,
                          color: Colors.white,
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${(indicator.value * 100).round()}%',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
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
        final isBrightness = indicator.type == _SwipeType.brightness;
        return Positioned(
          top: 0,
          bottom: 0,
          left: isBrightness ? 48 + insets.left : null,
          // On a computer clear of the round buttons on that edge.
          right: isBrightness
              ? null
              : (isDesktopPlatform ? 80 : 48) + insets.right,
          // Its own layer: the bar fills as the finger slides, at pointer rate.
          child: RepaintBoundary(
            child: Center(
              child: Container(
                width: 40,
                height: 140,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  children: [
                    Icon(
                      isBrightness
                          ? Icons.brightness_6_rounded
                          : indicator.value > 0
                          ? Icons.volume_up_rounded
                          : Icons.volume_off_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: RotatedBox(
                        quarterTurns: -1,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: indicator.value,
                            minHeight: 4,
                            backgroundColor: Colors.white24,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${(indicator.value * 100).round()}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Locks the screen against touches until [_unlock]. A firm tap in the
  /// hand says it took: the controls vanish with it, so nothing on screen
  /// confirms it otherwise.
  void _lock() {
    if (isMobilePlatform) HapticFeedback.mediumImpact();
    setState(() {
      _locked = true;
      _controlsVisible = false;
      _controlsAnimation.reverse();
      _hideTimer?.cancel();
    });
    _showLockPill();
  }

  void _unlock() {
    if (isMobilePlatform) HapticFeedback.mediumImpact();
    _lockPillTimer?.cancel();
    _lockPill.hide();
    setState(() => _locked = false);
  }

  /// Brings the unlock pill back for [LockPill.visibleFor].
  void _showLockPill() {
    if (!_locked) return;
    _lockPill.show(_now);
    _lockPillTimer?.cancel();
    _lockPillTimer = Timer(_lockPill.visibleFor, () {
      if (mounted) setState(() {});
    });
    setState(() {});
  }

  void _onUnlockPillTap() {
    if (_lockPill.tapPill(_now)) {
      _unlock();
    } else {
      _showLockPill();
    }
  }

  Widget _buildLockOverlay() {
    final visible = _lockPill.isVisible(_now);
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Center(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: !visible
                  ? const SizedBox(key: ValueKey('pill-off'), height: 40)
                  : KeyedSubtree(
                      key: const ValueKey('pill-on'),
                      child: _unlockPill(
                        GestureDetector(
                          onTap: _onUnlockPillTap,
                          // Words on it, so the deeper dimming: white 12pt text keeps
                          // AA over a white frame.
                          child: MediaGlass(
                            radius: 24,
                            dim: Colors.black.withValues(alpha: 0.6),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 10,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.lock_rounded,
                                    color: Colors.white,
                                    size: 16,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'player.tap_to_unlock'.tr(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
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

  Widget _buildControlsOverlay() {
    if (_isPip) return const SizedBox.shrink();
    final c = _controller;
    final initialized = c != null && c.value.isInitialized;
    final a = _affordances;
    final hasEpisodes = a.hasEpisodes;
    final hasServers = a.hasServers;
    final hasQualities = a.hasQualities;
    final hasLangSwitcher = a.hasLangs;
    final canDownload = a.canDownload;
    final isBuffering = c != null && c.value.isBuffering;

    // While the controls fade, their glass is held to its tint: an opacity
    // over refracting glass composites the glass and the picture under it on
    // every frame of the fade. The group gives the refraction back once the
    // fade has settled.
    //
    // The native bars fade themselves, in UIKit: an opacity over a hosted
    // view is a per-frame composite of it. So on that path the overlay is
    // held at full, and only what Flutter draws fades ([_fadeFlutter]).
    final native = _nativeBars;
    final body = IgnorePointer(
      ignoring: !_controlsVisible,
      child: Stack(
        children: [
          // Only over a picture. Over the loading, install and error cards it
          // takes every press meant for their buttons, and a moving mouse
          // keeps the controls up.
          if (!_initializing && _pluginRequired == null && _errorMessage == null)
            Positioned.fill(child: _fadeFlutter(const _ControlsScrim())),
          if (native)
            _buildNativeTopBar()
          else
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _holdsControls(
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    // One read of the picture for every button along the top,
                    // not one each (MediaGlass).
                    child: MediaGlassLayer(
                      child: Row(
                        children: [
                          Expanded(
                            child: PlayerTopBarRow(
                              portrait: _isPortrait,
                              leading: [
                                _IconButton(
                                  icon: Icons.arrow_back_ios_new_rounded,
                                  onTap: _exit,
                                ),
                                if (_canMinimise) _minimiseButton(),
                                const SizedBox(width: 3),
                              ],
                              // Text takes the hit but has no gesture, so a tap on
                              // the title did nothing while the same tap anywhere
                              // else on the dimmed video hides the controls.
                              title: IgnorePointer(child: _topTitle()),
                              // The action set outgrows a portrait phone: it scales a
                              // few percent there, so every one of them is on screen.
                              actions: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerEnd,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // TV and desktop only. A phone draws its bar
                                    // from the viewer's arrangement below, which
                                    // has the language pill in it — adding this one
                                    // as well put two SUB pills side by side.
                                    if (hasLangSwitcher &&
                                        (isTvPlatform ||
                                            isDesktopPlatform)) ...[
                                      _LangPill(
                                        label: (_currentLang ?? _kSubLang)
                                            .toUpperCase(),
                                        onTap: _openLangSheet,
                                      ),
                                      const SizedBox(width: 5),
                                    ],
                                    // CloudStream (cs:) sources are excluded from Watch2Gether
                                    // for now (they need an on-device plugin per peer).
                                    //
                                    if ((isTvPlatform || isDesktopPlatform) &&
                                        (_inParty ||
                                            !widget.args.provider.startsWith(
                                              'cs:',
                                            ))) ...[
                                      _IconButton(
                                        icon: _inParty
                                            ? Icons.groups_rounded
                                            : Icons.groups_2_rounded,
                                        color: _inParty
                                            ? AppColors.primary
                                            : null,
                                        onTap: _openWatchParty,
                                      ),
                                      const SizedBox(width: 2),
                                    ],
                                    // TV drops three phone-only affordances outright rather
                                    // than adapting them: orientation lock is meaningless on
                                    // a fixed landscape panel, PiP semantics differ on
                                    // leanback, and the touch lock swaps in an overlay whose
                                    // only escape is a non-focusable tap target — on a remote
                                    // that is an unrecoverable state.
                                    if (isTvPlatform) ...[
                                      _IconButton(
                                        icon: Icons.closed_caption_rounded,
                                        onTap: _openSubtitleSheet,
                                      ),
                                      const SizedBox(width: 2),
                                      if (canDownload) ...[
                                        _IconButton(
                                          icon: Icons.download_rounded,
                                          onTap: _startDownload,
                                        ),
                                        const SizedBox(width: 2),
                                      ],
                                      _IconButton(
                                        icon: Icons.settings_rounded,
                                        onTap: _openSettingsSheet,
                                      ),
                                      if (hasServers) ...[
                                        const SizedBox(width: 2),
                                        _IconButton(
                                          icon: Icons.dns_rounded,
                                          onTap: _openServerSheet,
                                        ),
                                      ],
                                      if (hasQualities) ...[
                                        const SizedBox(width: 2),
                                        _IconButton(
                                          icon: Icons.high_quality_rounded,
                                          onTap: () =>
                                              _openPanel(_SidePanel.quality),
                                        ),
                                      ],
                                      if (hasEpisodes) ...[
                                        const SizedBox(width: 2),
                                        _IconButton(
                                          icon: Icons.video_library_rounded,
                                          onTap: () =>
                                              _openPanel(_SidePanel.episodes),
                                        ),
                                      ],
                                    ] else if (!isDesktopPlatform) ...[
                                      // Phone: the viewer's arrangement, in their
                                      // order. What they keep off the bars is a
                                      // named row in the settings sheet.
                                      //
                                      // The capacity that PlayerControlsLayout
                                      // enforces is this bar's: the group is wrapped
                                      // in a FittedBox, so an extra button does not
                                      // wrap or scroll, it shrinks all of them.
                                      ..._controlsFor(
                                        PlayerControlSlot.topBar,
                                        topBar: true,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (isDesktopPlatform)
                            ValueListenableBuilder<bool>(
                              valueListenable: DesktopWindow.immersive,
                              builder: (_, imm, _) => imm
                                  ? const WindowButtons()
                                  : const SizedBox.shrink(),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (_isPortrait)
            Positioned(
              top: MediaQuery.paddingOf(context).top + _kPortraitTitleTop,
              left: 20,
              right: 20,
              child: _fadeFlutter(IgnorePointer(child: _topTitle())),
            ),
          // Not over the loading card or the error, which stand in its place.
          if (initialized &&
              !isDesktopPlatform &&
              !_initializing &&
              _errorMessage == null)
            _buildCenterPlayCluster(c),
          if (initialized)
            _buildBottomBar(c, hasEpisodes, hasServers, hasQualities),
        ],
      ),
    );
    final overlay = native
        ? FadeTransition(opacity: kAlwaysCompleteAnimation, child: body)
        : FadeTransition(
            opacity: _controlsAnimation,
            child: GlassHoldWhile(
              source: _controlsAnimation,
              moving: () => _controlsAnimation.isAnimating,
              child: body,
            ),
          );

    // IgnorePointer stops taps but leaves every button focusable, so on a
    // D-pad an invisible control would still take focus and fire on OK.
    final gated = isTvPlatform
        ? ExcludeFocus(excluding: !_controlsVisible, child: overlay)
        : overlay;

    // A stall while the controls are hidden used to show nothing at all — the
    // spinner lived inside the overlay and faded out with it. This one sits
    // outside the fade and cross-fades against it, so exactly one buffering
    // indicator is on screen: this, or the ring on the play button.
    Widget? spinner;
    if (isBuffering && !_initializing) {
      spinner = IgnorePointer(
        child: Center(
          // The system's own spinner on an iPhone, as AVKit draws it over a
          // stalled video; Material's ring everywhere else.
          child: defaultTargetPlatform == TargetPlatform.iOS
              ? const CupertinoActivityIndicator(
                  radius: 16,
                  color: Colors.white,
                )
              : const SizedBox(
                  width: 44,
                  height: 44,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2.8,
                  ),
                ),
        ),
      );
      if (!isDesktopPlatform) {
        spinner = FadeTransition(
          opacity: ReverseAnimation(_controlsAnimation),
          child: spinner,
        );
      }
    }
    // One shape whether buffering or not. Returning `gated` bare in one state
    // and inside a Stack in the other changed the widget type at this slot, so
    // every buffering flip unmounted and re-inflated the whole overlay —
    // slider, buttons, focus and all. media_kit reports buffering around every
    // seek, so each ±10 s tap rebuilt the controls from scratch twice.
    return Stack(fit: StackFit.expand, children: [gated, ?spinner]);
  }

  Widget _topTitle() => Text(
    _episodeTitle(),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(
      color: Colors.white,
      fontSize: 15,
      fontWeight: FontWeight.w700,
      shadows: _kControlShadow,
    ),
  );

  Widget _minimiseButton() => _IconButton(
    icon: Icons.keyboard_arrow_down_rounded,
    onTap: _dockToCorner,
    tooltip: 'player.minimise'.tr(),
  );

  /// One control of the cluster around play, or null when it does not apply.
  ///
  /// Transport only. Anything else the viewer drags in here renders nothing
  /// rather than a bare icon at 32pt beside the skip buttons — the cluster is
  /// pressed without looking and everything in it has to mean the same kind of
  /// thing.
  Widget? _centerControl(String id) {
    final a = _affordances;
    switch (id) {
      case 'previous':
        if (!a.hasEpisodes) return null;
        return _CenterIconButton(
          icon: Icons.skip_previous_rounded,
          enabled: _hasPrevEpisode,
          label: 'player.previous'.tr(),
          onTap: () => _partyEpisodeNav(_episodeIndex - 1),
        );
      case 'next':
        if (!a.hasEpisodes) return null;
        return _CenterIconButton(
          icon: Icons.skip_next_rounded,
          enabled: _hasNextEpisode,
          label: 'general.next'.tr(),
          onTap: () => _partyEpisodeNav(_episodeIndex + 1),
        );
      default:
        return null;
    }
  }

  /// The middle of the picture is where the scrub preview is drawn, so the
  /// buttons there step aside for it.
  Widget _buildCenterPlayCluster(PlayerController c) => _Selected<bool>(
    listenable: Listenable.merge([_seekBarDragging, _scrub]),
    select: () => _seekBarDragging.value || _scrub.value != null,
    builder: (_, scrubbing) => _buildTransport(c, scrubbing: scrubbing),
  );

  Widget _buildTransport(PlayerController c, {required bool scrubbing}) {
    final step = _seekSeconds;
    final centered = _layout.of(PlayerControlSlot.center);
    final previous = !_layoutDrivesBars || centered.contains('previous')
        ? _centerControl('previous')
        : null;
    final next = !_layoutDrivesBars || centered.contains('next')
        ? _centerControl('next')
        : null;
    void rewind() {
      _seekRelative(Duration(seconds: -step));
      _showSeekRipple(-1);
    }

    void forward() {
      _seekRelative(Duration(seconds: step));
      _showSeekRipple(1);
    }

    final flutter = Visibility.maintain(
      visible: !scrubbing,
      child: MediaGlassLayer(
        child: PlayerTransportRow(
          previous: previous,
          next: next,
          rewind: _CenterIconButton(icon: _rewindIconFor(step), onTap: rewind),
          playPause: ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: c,
            builder: (_, value, _) => _CenterIconButton(
              icon: value.isPlaying
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              onTap: _togglePlay,
              large: true,
              busy: value.isBuffering,
              focusNode: isTvPlatform ? _tvPlayFocus : null,
            ),
          ),
          forward: _CenterIconButton(
            icon: _forwardIconFor(step),
            onTap: forward,
          ),
        ),
      ),
    );
    if (!_nativeBars) return flutter;

    final episodes = previous != null || next != null;
    NativeBarItem episode(String id, Widget? shown, bool enabled, int to) =>
        NativeBarItem(
          id: id,
          symbol: playerSymbol(id),
          semanticLabel: _controlName(id),
          hidden: shown == null,
          enabled: enabled,
          extent: 52,
          glyph: 17,
          onPressed: () => _partyEpisodeNav(to),
        );
    return _Selected<(bool, bool)>(
      listenable: c,
      select: () => (c.value.isPlaying, c.value.isBuffering),
      builder: (context, state) => Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: episodes ? 420 : 280),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: NativeGlassBar(
              look: NativeBarLook.cluster,
              // Transport has physical direction even in an RTL interface.
              direction: TextDirection.ltr,
              spread: BarSpread.even,
              shown: _controlsVisible && !scrubbing,
              accent: AppColors.primary,
              items: [
                if (episodes)
                  episode(
                    'previous',
                    previous,
                    _hasPrevEpisode,
                    _episodeIndex - 1,
                  ),
                NativeBarItem(
                  id: 'rewind',
                  symbol: rewindSymbol(step),
                  semanticLabel: 'player.rewind_by'.tr(args: ['$step']),
                  extent: 52,
                  glyph: 22,
                  onPressed: rewind,
                ),
                NativeBarItem(
                  id: 'play',
                  symbol: playerSymbol(state.$1 ? 'pause' : 'play'),
                  semanticLabel: (state.$1 ? 'player.pause' : 'player.play')
                      .tr(),
                  extent: 72,
                  glyph: 28,
                  prominent: true,
                  busy: state.$2,
                  onPressed: _togglePlay,
                ),
                NativeBarItem(
                  id: 'forward',
                  symbol: forwardSymbol(step),
                  semanticLabel: 'player.forward_by'.tr(args: ['$step']),
                  extent: 52,
                  glyph: 22,
                  onPressed: forward,
                ),
                if (episodes)
                  episode('next', next, _hasNextEpisode, _episodeIndex + 1),
              ],
              fallback: (_) => _fadeFlutter(flutter),
            ),
          ),
        ),
      ),
    );
  }

  /// What Flutter draws on the native path fades on its own; elsewhere the
  /// whole overlay fades and this is a no-op.
  Widget _fadeFlutter(Widget child) => _nativeBars
      ? FadeTransition(opacity: _controlsAnimation, child: child)
      : child;

  /// A native menu holds the controls up while it is open.
  void _nativeMenuOpened() => _hideTimer?.cancel();

  void _nativeMenuClosed() => _scheduleHide();

  /// The phone's top bar on the native path: back and the actions as two
  /// glass bars, the title between them in Flutter. No FittedBox: a scale
  /// over a hosted view does not reach UIKit, so a bar that does not fit
  /// draws its Flutter fallback instead.
  Widget _buildNativeTopBar() {
    final faces = _facesFor(PlayerControlSlot.topBar, topBar: true);
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: PlayerTopBarRow(
            portrait: _isPortrait,
            leading: [
              NativeGlassBar(
                look: NativeBarLook.cluster,
                shown: _controlsVisible,
                items: [
                  NativeBarItem(
                    id: 'back',
                    symbol: playerSymbol('back'),
                    semanticLabel: 'general.back'.tr(),
                    extent: 44,
                    size: 38,
                    onPressed: _exit,
                  ),
                  if (_canMinimise)
                    NativeBarItem(
                      id: 'minimise',
                      symbol: playerSymbol('minimise'),
                      semanticLabel: 'player.minimise'.tr(),
                      extent: 44,
                      size: 38,
                      onPressed: _dockToCorner,
                    ),
                ],
                fallback: (_) => _fadeFlutter(
                  MediaGlassLayer(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _IconButton(
                          icon: Icons.arrow_back_ios_new_rounded,
                          onTap: _exit,
                        ),
                        if (_canMinimise) _minimiseButton(),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 3),
            ],
            title: _fadeFlutter(IgnorePointer(child: _topTitle())),
            actions: faces.isEmpty
                ? const SizedBox.shrink()
                : NativeGlassBar(
                    look: NativeBarLook.capsule,
                    shown: _controlsVisible,
                    accent: AppColors.primary,
                    onMenuOpen: _nativeMenuOpened,
                    onMenuClose: _nativeMenuClosed,
                    items: [for (final f in faces) f.toNative()],
                    fallback: (_) => _fadeFlutter(
                      MediaGlassLayer(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [for (final f in faces) _flutterIcon(f)],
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

  /// The unlock pill: the one control while the screen is locked, up
  /// whatever the controls' fade is doing.
  Widget _unlockPill(Widget flutter) => NativeGlassBar(
    look: NativeBarLook.capsule,
    dim: Colors.black.withValues(alpha: 0.6),
    items: [
      NativeBarItem(
        id: 'unlock',
        symbol: playerSymbol('unlock'),
        title: 'player.tap_to_unlock'.tr(),
        semanticLabel: 'player.tap_to_unlock'.tr(),
        glyph: 13,
        onPressed: _onUnlockPillTap,
      ),
    ],
    fallback: (_) => flutter,
  );

  Widget _buildDesktopControlRow(
    PlayerController c,
    bool hasEpisodes,
    bool hasServers,
    bool hasQualities,
    bool hasPrev,
    bool hasNext,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 2),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ValueListenableBuilder<DesktopVolume>(
                valueListenable: _desktopVolumeNote,
                builder: (_, volume, _) => _DesktopVolumeControl(
                  volume: volume.applied,
                  max: _maxVolume,
                  onChanged: _setPlayerVolume,
                  onToggleMute: _toggleMute,
                ),
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasEpisodes) ...[
                _IconButton(
                  icon: Icons.skip_previous_rounded,
                  onTap: () {
                    if (_episodeIndex - 1 >= 0) {
                      _partyEpisodeNav(_episodeIndex - 1);
                    }
                  },
                ),
                const SizedBox(width: 4),
              ],
              _IconButton(
                icon: _rewindIconFor(_seekSeconds),
                onTap: () {
                  _seekRelative(-_seekStep);
                  _showSeekRipple(-1);
                },
              ),
              const SizedBox(width: 6),
              SelectBuilder<bool>(
                listenable: c,
                select: () => c.value.isPlaying,
                builder: (_, playing) => _IconButton(
                  icon: playing
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  onTap: _togglePlay,
                ),
              ),
              const SizedBox(width: 6),
              _IconButton(
                icon: _forwardIconFor(_seekSeconds),
                onTap: () {
                  _seekRelative(_seekStep);
                  _showSeekRipple(1);
                },
              ),
              if (hasEpisodes) ...[
                const SizedBox(width: 4),
                _IconButton(
                  icon: Icons.skip_next_rounded,
                  onTap: () {
                    if (_hasNextEpisode) {
                      _partyEpisodeNav(_episodeIndex + 1);
                    }
                  },
                ),
              ],
            ],
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _BottomTextButton(
                      icon: Icons.speed_rounded,
                      label: _speedLabel(_playbackSpeed),
                      enabled: true,
                      onTap: _openSpeedSheet,
                    ),
                    _IconButton(
                      icon: Icons.closed_caption_rounded,
                      onTap: _openSubtitleSheet,
                    ),
                    const SizedBox(width: 4),
                    _IconButton(
                      icon: Icons.settings_rounded,
                      onTap: _openSettingsSheet,
                    ),
                    if (hasServers) ...[
                      const SizedBox(width: 4),
                      _IconButton(
                        icon: Icons.dns_rounded,
                        onTap: _openServerSheet,
                      ),
                    ],
                    if (hasQualities) ...[
                      const SizedBox(width: 4),
                      _IconButton(
                        icon: Icons.high_quality_rounded,
                        onTap: () => _openPanel(_SidePanel.quality),
                      ),
                    ],
                    if (hasEpisodes) ...[
                      const SizedBox(width: 4),
                      _IconButton(
                        icon: Icons.video_library_rounded,
                        onTap: () => _openPanel(_SidePanel.episodes),
                      ),
                    ],
                    // The mini player: a tap docks it in a corner of the app,
                    // a long press pops the whole window out above every other
                    // window. It had no button at all — the phone's PiP
                    // control lives in the layout rows, which this row does
                    // not draw — so only the I key could reach it.
                    const SizedBox(width: 4),
                    _IconButton(
                      icon: Icons.picture_in_picture_alt_rounded,
                      onTap: _openMiniPlayer,
                      onLongPress: _toggleDesktopMini,
                      tooltip: 'player.mini_popout_hint'.tr(),
                    ),
                    const SizedBox(width: 4),
                    _IconButton(
                      icon: _isFullscreen
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded,
                      onTap: _toggleFullscreen,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Keeps the elapsed label as wide as the total one, so the bar does not jump
  /// sideways the moment playback crosses an hour.
  String _positionLabel(Duration position, Duration total) =>
      total.inHours > 0 && position.inHours == 0
      ? '00:${_formatDuration(position)}'
      : _formatDuration(position);

  /// End of the buffered range covering the playhead, or null when the engine
  /// reports no ranges (media_kit does not publish them).
  double? _bufferedMs(VideoPlayerValue value, double maxMs) {
    final position = value.position.inMilliseconds;
    var end = -1;
    for (final range in value.buffered) {
      if (range.start.inMilliseconds <= position &&
          range.end.inMilliseconds > end) {
        end = range.end.inMilliseconds;
      }
    }
    return end < 0 ? null : end.toDouble().clamp(0.0, maxMs);
  }

  /// Preview width: a phone held upright has less room above the bar.
  double get _previewWidth => isDesktopPlatform || !_isPortrait ? 208.0 : 176.0;

  /// The video's own shape, so a 4:3 or a 2.39:1 frame is not squashed into
  /// 16:9. Clamped: a bad or not-yet-known ratio falls back to 16:9.
  double get _previewAspect {
    final r = _controller?.value.aspectRatio ?? 0;
    return r.isFinite && r > 0 ? r.clamp(1.25, 2.4) : 16 / 9;
  }

  /// [position] snapped to the grid the frame cache already works on.
  ///
  /// Both scrub cards are rebuilt on every pointer sample, and both of them
  /// then asked [_previewImage] and [_segmentAt] about a position a
  /// millisecond away from the last one — a walk over the VTT cue list and a
  /// loop over every skip interval, on the thread drawing the next frame. The
  /// picture was never finer than this grid anyway: [_GeneratedFramePreview]
  /// rounds to the same bucket before it asks the decoder, so asking about the
  /// bucket instead costs the card nothing and makes both lookups repeat.
  static Duration _previewBucket(Duration position) {
    const bucket = FramePreviewService.bucketMs;
    final ms = position.inMilliseconds;
    return Duration(milliseconds: (ms <= 0 ? 0 : ms ~/ bucket) * bucket);
  }

  /// "Opening" or "Ending" when [position] falls inside one.
  String? _segmentAt(Duration position) {
    for (final i in _skips.intervals) {
      if (position >= i.start && position < i.end) {
        return (i.type == 'ed'
                ? 'player.segment_ending'
                : 'player.segment_opening')
            .tr();
      }
    }
    return null;
  }

  static String _signedDelta(Duration target, Duration from) {
    final d = target - from;
    if (d.inSeconds.abs() < 2) return '';
    final sign = d.isNegative ? '−' : '+';
    final abs = d.abs();
    final h = abs.inHours;
    final m = abs.inMinutes % 60;
    final sec = (abs.inSeconds % 60).toString().padLeft(2, '0');
    return h > 0
        ? '$sign$h:${m.toString().padLeft(2, '0')}:$sec'
        : '$sign$m:$sec';
  }

  /// The framed picture for [position], from the storyboard when the source
  /// has one and from the decoder otherwise; null when neither exists.
  Widget? _previewImage(
    Duration position,
    double w,
    double h, {
    bool prefetch = false,
  }) {
    final thumb = _thumbnailsFailed ? null : _thumbnailAt(position);
    if (thumb != null) {
      return _PreviewFrame(
        width: w,
        height: h,
        child: _buildThumbnailImage(thumb, displayWidth: w, displayHeight: h),
      );
    }
    if (_canGeneratePreview) {
      return _GeneratedFramePreview(
        url: _videoUrl!,
        headers: _headers,
        positionMs: position.inMilliseconds,
        width: w,
        height: h,
        hls: _isHls,
        prefetch: prefetch,
      );
    }
    return null;
  }

  Widget _buildScrubPreviewCard(
    Duration position, {
    required Duration total,
    double? caretX,
  }) {
    final w = _previewWidth;
    final h = w / _previewAspect;
    // The time reads exactly where the thumb is; only the picture and the
    // segment tag are bucketed, because neither can be finer than the bucket.
    final frameAt = _previewBucket(position);
    return _ScrubPreviewCard(
      frame: _previewImage(frameAt, w, h),
      width: w,
      time: total > Duration.zero
          ? '${_formatDuration(position)} / ${_formatDuration(total)}'
          : _formatDuration(position),
      segment: _segmentAt(frameAt),
      caretX: caretX,
    );
  }

  /// The seek bar, with the scrub preview floating above it.
  ///
  /// The preview is positioned out of the bar's own box instead of being a
  /// sibling in the column: as a sibling it grew the bottom bar and shoved the
  /// whole thing upward the instant a drag began — out from under the finger
  /// holding the thumb. Measuring inside the bar's box also lines the popup up
  /// with the thumb, which the previous guess at the label widths did not.
  /// Stops the page-wide gestures firing on a touch that starts on a control.
  ///
  /// The whole player sits under one GestureDetector, so a press on the seek
  /// bar also reached the 2x speed boost: scrubbing quietly doubled playback
  /// speed. An empty long press used to be declared here to take that one out
  /// of the arena — the innermost recogniser wins among equals — but winning
  /// is the problem, not who wins: whichever long press takes the pointer at
  /// 500 ms cancels the Slider's drag, and Slider's onCancel commits a seek to
  /// the press point. The outer long press is now simply not registered while
  /// the controls are up (player_page.dart), which is the only time this bar
  /// is hit-testable at all — IgnorePointer gates the overlay on
  /// `_controlsVisible` — so there is nothing left here to absorb.
  ///
  /// What does still need absorbing is the page-wide scale recogniser. It
  /// accepts at kPanSlop (36 pt of travel in any direction) where the Slider
  /// accepts at kTouchSlop (18 pt horizontally), so a drag steeper than about
  /// 60° crosses the pan radius before the slider's — and a finger that
  /// started on the thumb then arced upward dimmed the screen or moved the
  /// volume instead of scrubbing. A vertical-drag claim here accepts at 18 pt
  /// and beats the scale recogniser to it, while never contesting a horizontal
  /// drag, so the bar keeps its own gesture and the page keeps the rest.
  ///
  /// deferToChild, so the slider keeps its own hit area exactly.
  Widget _absorbAncestorGestures(Widget child) => GestureDetector(
    behavior: HitTestBehavior.deferToChild,
    onVerticalDragStart: (_) {},
    onVerticalDragUpdate: (_) {},
    onVerticalDragEnd: (_) {},
    child: child,
  );

  /// The steps the seek bar is cut into, or null while the duration is unknown
  /// or nothing is driving the bar by discrete steps.
  ///
  /// A continuous Slider moves by a tenth of its range for every screen-reader
  /// swipe — twelve minutes on a two-hour film, which is not a seek anyone can
  /// aim with. Ten-second steps answer that, and the count is held between 120
  /// and 360: the floor keeps a short clip from snapping in visible jumps,
  /// since Slider draws the thumb at the nearest step, and the ceiling keeps a
  /// long film from taking hundreds of swipes to cross.
  ///
  /// But `divisions` makes the Slider DISCRETE for everyone, finger included:
  /// the ceiling of 360 means a two-hour film snaps in 20-second jumps and a
  /// two-and-a-half-hour one in 25, so a drag cannot land on a scene — the bar
  /// stutters under the thumb instead of following it. The accessible step and
  /// a precise drag want opposite things from the same field, so ask who is
  /// driving: with a screen reader on, keep the steps; with a finger on the
  /// glass, stay continuous. `accessibleNavigation` is exactly that question,
  /// and it rebuilds when assistive tech is switched on mid-playback.
  int? _seekDivisions(double maxMs) {
    if (maxMs <= 0) return null;
    if (!MediaQuery.accessibleNavigationOf(context)) return null;
    return (maxMs / 10000).round().clamp(120, 360);
  }

  Widget _buildSeekBar({
    required VideoPlayerValue value,
    required double sliderVal,
    required double maxMs,
    required bool scrubbing,
    required Duration previewPosition,
  }) {
    final Widget bar = isTvPlatform
        ? _TvSeekBar(
            focusNode: _tvSeekFocus,
            positionMs: sliderVal,
            durationMs: maxMs,
            scrubbing: scrubbing,
          )
        : _absorbAncestorGestures(
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
                activeTrackColor: AppColors.primary,
                inactiveTrackColor: Colors.white24,
                secondaryActiveTrackColor: Colors.white38,
                thumbColor: Colors.white,
                overlayColor: AppColors.primary.withValues(alpha: 0.2),
              ),
              child: Slider(
                value: sliderVal,
                min: 0,
                max: maxMs,
                divisions: _seekDivisions(maxMs),
                // Without this a screen reader reads the bar as "32 percent",
                // which says nothing about where in the episode it is.
                semanticFormatterCallback: (v) =>
                    _formatDuration(Duration(milliseconds: v.round())),
                secondaryTrackValue: _bufferedMs(value, maxMs),
                onChangeStart: (v) {
                  FramePreviewService.scrubbing = true;
                  _seekBarDragging.value = true;
                  _sliderDragValue.value = v;
                  _hideTimer?.cancel();
                },
                onChanged: (v) {
                  _sliderDragValue.value = v;
                  _hideTimer?.cancel();
                },
                onChangeEnd: (v) {
                  FramePreviewService.scrubbing = false;
                  _seekBarDragging.value = false;
                  unawaited(FramePreviewService.endScrub());
                  // The drag value is handed straight back the moment the seek
                  // is issued: from here on the engine's own pending target
                  // holds the thumb, and it releases it when the seek actually
                  // lands rather than after a wall-clock second. A refused
                  // seek — the party gate — publishes no target, so the bar
                  // drops back to the playhead at once instead of pinning to a
                  // position nobody is seeking to.
                  _issueSeek(
                    Duration(milliseconds: v.toInt()),
                    source: _SeekSource.absolute,
                  );
                  _sliderDragValue.value = null;
                },
              ),
            ),
          );

    final showPreview = scrubbing && !_isLive;

    // The wrapper is unconditional: swapping it in when the preview appears
    // would rebuild the slider mid-drag and drop the gesture.
    return LayoutBuilder(
      builder: (context, box) {
        final previewWidth = _previewWidth;
        // Each bar insets its track by its own overlay allowance.
        final inset = isTvPlatform ? 24.0 : 16.0;
        final track = (box.maxWidth - inset * 2).clamp(0.0, double.infinity);
        final fraction = maxMs > 0 ? (sliderVal / maxMs).clamp(0.0, 1.0) : 0.0;
        // Right to left the bar fills from the right, so the thumb is at the
        // mirrored x. Measured from the left either way, because Positioned
        // below places the card from the left edge: in Arabic the card used to
        // sit on the far side of the bar from the thumb, its caret over empty
        // track.
        final travelled = Directionality.of(context) == TextDirection.rtl
            ? 1 - fraction
            : fraction;
        final thumbX = inset + travelled * track;
        // Kept 8pt off either edge; the caret still points at the thumb when
        // the card cannot centre over it.
        final left = (thumbX - previewWidth / 2).clamp(
          8.0,
          (box.maxWidth - previewWidth - 8).clamp(8.0, double.infinity),
        );
        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (isDesktopPlatform)
              DesktopSeekHover(
                enabled: !scrubbing && !_isLive,
                total: value.duration,
                cardWidth: previewWidth,
                inset: inset,
                card: (at, caretX) => _buildScrubPreviewCard(
                  at,
                  total: value.duration,
                  caretX: caretX,
                ),
                child: bar,
              )
            else
              bar,
            _buildReactionHeatmap(inset),
            if (showPreview)
              ValueListenableBuilder<bool>(
                valueListenable: _seekBarDragging,
                // TV scrubs with the D-pad, with no finger to lift.
                builder: (_, dragging, card) =>
                    dragging || isTvPlatform ? card! : const SizedBox.shrink(),
                child: Positioned(
                  left: left,
                  bottom: 40,
                  child: _buildScrubPreviewCard(
                    previewPosition,
                    total: value.duration,
                    caretX: thumbX - left,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// How many right-hand controls fit beside [leftCount] transport buttons.
  ///
  /// One _IconButton is 38pt of icon inside 3pt of transparent padding a side,
  /// so 44pt each, and the bar has 16pt of padding on both edges.
  int _fittingControls(double width, int leftCount) {
    const double slot = 44;
    const double edges = 32;
    final room = width - edges - leftCount * slot;
    if (room <= 0) return 0;
    return (room / slot).floor();
  }

  /// Portrait phones render the bottom row icon-only.
  ///
  /// Landscape and desktop have the width for labels, and the value-carrying
  /// ones — speed, server, quality — are worth reading there. Portrait does
  /// not: with labels the row wants roughly 426pt against roughly 361pt of bar,
  /// so its tail sat past the right edge of a scroll view with no scrollbar.
  /// Dropping the labels is what lets the rarely-used icons live down here
  /// instead of crowding the title out of the top bar.
  ///
  /// Up to four buttons fit with their words, and four is what the shipped
  /// arrangement draws, so only a fuller one goes without.
  bool get _compactBottomBar {
    if (!_isPortrait || isTvPlatform || isDesktopPlatform) return false;
    const sidewaysOnly = {'lock', 'fit', 'shader', 'sleep', 'moment'};
    var drawn = 0;
    for (final slot in const [
      PlayerControlSlot.bottomLeft,
      PlayerControlSlot.bottomRight,
    ]) {
      for (final id in _layout.of(slot)) {
        if (sidewaysOnly.contains(id)) continue;
        if (_topBarFace(id) != null) drawn++;
      }
    }
    return drawn > 4;
  }

  // ── the bars, built from the viewer's arrangement ──────────────────────────
  //
  // Phone only. A television's top bar is where the D-pad lands first and a
  // desktop window has its own row, so both keep the arrangement they were
  // built with — an editor shaped like a phone must not govern them.
  //
  // Layout answers WHERE a control goes. It does not answer whether the control
  // can exist: a film has no episodes, a device without shader support has no
  // Anime4K, a `cs:` provider cannot join a party. Those are affordances, they
  // are checked here, and a control that fails one renders nothing rather than
  // an inert button. See PlayerControlsLayout's own note on the distinction.

  /// Whether the viewer's arrangement drives the bars on this platform.
  bool get _layoutDrivesBars => !isTvPlatform && !isDesktopPlatform;

  /// The controls on neither bar, for the settings sheet to list by name.
  /// Left out: the ones the sheet has a row of its own for.
  List<PlayerControlFace> get _offTheBars {
    if (!_layoutDrivesBars) return const [];
    const own = {
      'shader',
      'fit',
      'sleep',
      'cast',
      'language',
      'stats',
      'moment',
    };
    return [
      for (final id in _layout.of(PlayerControlSlot.hidden))
        if (!own.contains(id)) ?_topBarFace(id),
    ];
  }

  /// Which controls this build has taken out of the bottom row and put on the
  /// top bar. See [resolvedLockSlot] and [kLandscapeHoistOrder].
  ///
  /// Computed rather than stored, and recomputed every build, because the move
  /// is about which way the phone is held and the saved arrangement has no
  /// orientation in it. Writing it back would rewrite the viewer's choice
  /// every time they turned the device, and they would never get it back on
  /// turning it again.
  List<String> get _hoisted {
    if (!_layoutDrivesBars || _isPortrait) return const [];
    // What the top bar is really drawing. An id stored up there that fails its
    // affordance — `episodes` on a film — takes no room, and counting it
    // refused hoists the bar could have taken.
    var rendered = 0;
    for (final id in _layout.of(PlayerControlSlot.topBar)) {
      if (_topBarControl(id) != null) rendered++;
    }

    final out = <String>[];
    // The lock keeps its own rule: landscape-only, and never hoisted out of
    // `hidden`, because hiding is a decision and an absence is not.
    if (_layout.slotOf('lock') != PlayerControlSlot.topBar &&
        resolvedLockSlot(
              stored: _layout.slotOf('lock'),
              portrait: _isPortrait,
              topBarCount: rendered,
            ) ==
            PlayerControlSlot.topBar) {
      out.add('lock');
    }

    final candidates = <String>[];
    for (final id in kLandscapeHoistOrder) {
      final stored = _layout.slotOf(id);
      // Only out of the bottom row: `topBar` is already there and would draw
      // twice, `hidden` is a decision.
      if (stored != PlayerControlSlot.bottomLeft &&
          stored != PlayerControlSlot.bottomRight) {
        continue;
      }
      if (_topBarControl(id) == null) continue;
      candidates.add(id);
    }
    out.addAll(
      landscapeHoists(
        candidates: candidates,
        topBarRendered: rendered + out.length,
      ),
    );
    return out;
  }

  /// The viewer-facing name of [id], for VoiceOver on the native bars.
  String _controlName(String id) =>
      PlayerControlCatalogue.byId(id)?.labelKey.tr() ?? id;

  /// One control as it appears on the TOP bar: a bare icon, no label.
  Widget? _topBarControl(String id) {
    final face = _topBarFace(id);
    return face == null ? null : _flutterIcon(face);
  }

  /// [face] as the Flutter top-bar button it has always been.
  Widget _flutterIcon(PlayerControlFace face) {
    if (face.pill) {
      // Its own gap: every other control on this bar is an _IconButton, whose
      // 44pt tap target already carries 3pt of transparent padding a side.
      // The pill has none, so without this it sits flush against its
      // neighbour.
      return Padding(
        padding: const EdgeInsets.only(right: 5),
        child: _LangPill(label: face.label!, onTap: face.onTap!),
      );
    }
    return _IconButton(
      icon: face.icon,
      enabled: face.enabled,
      color: face.active ? AppColors.primary : null,
      onTap: face.onTap!,
      onLongPress: face.onLongPress,
      tooltip: face.tooltip,
    );
  }

  PlayerControlFace _sleepFace({String? label}) {
    final menu = _nativeBars ? _sleepMenu : null;
    return PlayerControlFace(
      id: 'sleep',
      icon: Icons.bedtime_rounded,
      semanticLabel: _controlName('sleep'),
      label: label,
      // Filled while armed, but not tinted: the Flutter button never was.
      symbol: _sleepArmed ? 'moon.zzz.fill' : 'moon.zzz',
      onTap: _openSleepSheet,
      menu: menu?.rows,
      menuPrimary: menu != null,
      onMenu: menu?.pick,
    );
  }

  /// One control as the top bar shows it, or null when it cannot exist now.
  PlayerControlFace? _topBarFace(String id) {
    final a = _affordances;
    final name = _controlName(id);
    switch (id) {
      case 'language':
        if (!a.hasLangs) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.translate_rounded,
          semanticLabel: name,
          pill: true,
          label: (_currentLang ?? _kSubLang).toUpperCase(),
          onTap: _openLangSheet,
        ).withMenu(_nativeBars ? _langMenu : null);
      case 'subtitles':
        return PlayerControlFace(
          id: id,
          icon: Icons.closed_caption_rounded,
          semanticLabel: name,
          onTap: _openSubtitleSheet,
        ).withMenu(_nativeBars ? _subtitleMenu : null);
      case 'settings':
        return PlayerControlFace(
          id: id,
          icon: Icons.settings_rounded,
          semanticLabel: name,
          onTap: _openSettingsSheet,
        );
      case 'orientation':
        return PlayerControlFace(
          id: id,
          icon: Icons.screen_rotation_rounded,
          symbol: orientationSymbol(portrait: _isPortrait),
          semanticLabel: name,
          onTap: _toggleOrientation,
        );
      case 'lock':
        // Portrait only ever had one way out of the lock overlay and it is a
        // tap target the D-pad cannot reach; the button is landscape-only for
        // that reason, not for room.
        if (_isPortrait) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.lock_rounded,
          semanticLabel: name,
          onTap: _lock,
        );
      case 'moment':
        // Upright it is in the settings sheet: that row has room for four.
        if (!_canSaveMoment || _isPortrait) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.bookmark_add_rounded,
          semanticLabel: name,
          onTap: () => unawaited(_saveMoment()),
        );
      case 'stats':
        return PlayerControlFace(
          id: id,
          icon: Icons.info_rounded,
          semanticLabel: name,
          active: _showPlayerInfo,
          onTap: () => setState(() => _showPlayerInfo = !_showPlayerInfo),
        );
      case 'speed':
        return PlayerControlFace(
          id: id,
          icon: Icons.speed_rounded,
          semanticLabel: name,
          onTap: _cycleSpeed,
          onLongPress: _openSpeedSheet,
        ).withMenu(_nativeBars ? _speedMenu : null);
      case 'server':
        if (!a.hasServers) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.dns_rounded,
          semanticLabel: name,
          onTap: _openServerSheet,
        ).withMenu(_nativeBars ? _serverMenu : null);
      case 'quality':
        if (!a.hasQualities) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.high_quality_rounded,
          semanticLabel: name,
          onTap: () => _openPanel(_SidePanel.quality),
        ).withMenu(_nativeBars ? _qualityMenu : null);
      case 'episodes':
        if (!a.hasEpisodes) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.video_library_rounded,
          semanticLabel: name,
          onTap: () => _openPanel(_SidePanel.episodes),
        );
      case 'previous':
        if (!a.hasEpisodes) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.skip_previous_rounded,
          semanticLabel: name,
          enabled: _hasPrevEpisode,
          onTap: () => _partyEpisodeNav(_episodeIndex - 1),
        );
      case 'next':
        if (!a.hasEpisodes) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.skip_next_rounded,
          semanticLabel: name,
          enabled: _hasNextEpisode,
          onTap: () => _partyEpisodeNav(_episodeIndex + 1),
        );
      case 'shader':
        if (!(_controller?.supportsShaders ?? false)) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.auto_awesome_rounded,
          semanticLabel: name,
          active: !_shaderPreset.isOff,
          onTap: _openShaderSheet,
        );
      case 'fit':
        return PlayerControlFace(
          id: id,
          icon: _fitIcon(_fit),
          symbol: _fitSymbol(_fit),
          semanticLabel: name,
          // Forward on a tap, back on a hold. Three modes and a glyph that
          // names the current one leaves nothing for a dialog to add — and a
          // hold that steps backwards is worth more than one that opens a list
          // of what the taps already walk through. The native button opens
          // all three as its menu instead, the current one checked.
          onTap: _cycleFit,
          onLongPress: () => _cycleFit(step: -1),
        ).withMenu(_nativeBars ? _fitMenu : null);
      case 'sleep':
        if (_isLive) return null;
        return _sleepFace();
      case 'cast':
        if (!_canCast) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.cast_rounded,
          semanticLabel: name,
          active: _cast.isCasting,
          onTap: _openCastSheet,
        );
      case 'party':
        // CloudStream sources need an on-device plugin per peer, so they are
        // out of Watch2Gether until every peer can resolve them.
        if (!_inParty && widget.args.provider.startsWith('cs:')) return null;
        return PlayerControlFace(
          id: id,
          icon: _inParty ? Icons.groups_rounded : Icons.groups_2_rounded,
          semanticLabel: name,
          active: _inParty,
          onTap: _openWatchParty,
        );
      case 'pip':
        // Android enters through the activity's own params and iOS hands the
        // episode to a native player the system can float, so the button means
        // something on both. On the desktop a tap docks the player in a corner
        // of the app, and a long press pops the window out above the others.
        if (isDesktopPlatform) {
          return PlayerControlFace(
            id: id,
            icon: Icons.picture_in_picture_alt_rounded,
            onTap: _openMiniPlayer,
            onLongPress: _toggleDesktopMini,
            semanticLabel: name,
            tooltip: 'player.mini_popout_hint'.tr(),
          );
        }
        if (!isAndroidPlatform && !isIosPlatform) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.picture_in_picture_rounded,
          semanticLabel: name,
          onTap: _enterPip,
        );
      case 'download':
        if (!a.canDownload) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.download_rounded,
          semanticLabel: name,
          onTap: _startDownload,
        );
    }
    return null;
  }

  /// [face] as the Flutter bottom-row button it has always been.
  Widget _flutterBottom(PlayerControlFace face) {
    if (!face.labelled) return _flutterIcon(face);
    return _BottomTextButton(
      icon: face.icon,
      label: face.label!,
      compactLabel: face.compactLabel,
      compact: face.compact,
      enabled: face.enabled,
      onTap: face.onTap!,
    );
  }

  /// One control as the bottom row shows it.
  ///
  /// Labelled where the label carries live state the icon cannot — the current
  /// server, the resolved quality, the speed, the sleep countdown. Everything
  /// else falls back to the same icon the top bar uses, so a control keeps its
  /// identity wherever the viewer puts it.
  PlayerControlFace? _bottomFace(String id) {
    final a = _affordances;
    final compact = _compactBottomBar;
    final name = _controlName(id);
    switch (id) {
      case 'lock':
        // Portrait has exactly one way out of the lock overlay and it is a tap
        // target a D-pad cannot reach, so there is no button to press down
        // here; landscape normally draws it on the top bar instead. What is
        // left is the case resolvedLockSlot refuses to hoist — a top bar with
        // no room — and it still has to render, or the viewer would simply
        // lose the control.
        if (isTvPlatform || _isPortrait) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.lock_rounded,
          semanticLabel: name,
          label: 'player.lock'.tr(),
          compact: compact,
          enabled: true,
          onTap: _lock,
        );
      case 'previous':
        if (!a.hasEpisodes) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.skip_previous_rounded,
          semanticLabel: name,
          label: 'player.previous'.tr(),
          compact: compact,
          enabled: _hasPrevEpisode,
          onTap: () => _partyEpisodeNav(_episodeIndex - 1),
        );
      case 'next':
        if (!a.hasEpisodes) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.skip_next_rounded,
          semanticLabel: name,
          label: 'general.next'.tr(),
          compact: compact,
          enabled: _hasNextEpisode,
          onTap: () => _partyEpisodeNav(_episodeIndex + 1),
        );
      case 'speed':
        return PlayerControlFace(
          id: id,
          icon: Icons.speed_rounded,
          semanticLabel: name,
          label: _speedLabel(_playbackSpeed),
          compact: compact,
          onTap: _openSpeedSheet,
          onLongPress: _openSpeedSheet,
        ).withMenu(_nativeBars ? _speedMenu : null);
      case 'server':
        if (isTvPlatform || !a.hasServers) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.dns_rounded,
          semanticLabel: name,
          label: _currentServer ?? '—',
          compact: compact,
          onTap: _openServerSheet,
        ).withMenu(_nativeBars ? _serverMenu : null);
      case 'quality':
        if (isTvPlatform || !a.hasQualities) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.high_quality_rounded,
          semanticLabel: name,
          label: _qualityChipLabel,
          // The height is the point of this button, so it stays readable
          // even where every other label is dropped.
          compactLabel: _qualityChipShort,
          compact: compact,
          onTap: () => _openPanel(_SidePanel.quality),
        ).withMenu(_nativeBars ? _qualityMenu : null);
      case 'episodes':
        if (isTvPlatform || !a.hasEpisodes) return null;
        return PlayerControlFace(
          // The same glyph the top bar draws. A control that changes its face
          // when the viewer moves it stops being the control they moved.
          id: id,
          icon: Icons.video_library_rounded,
          semanticLabel: name,
          label: 'player.episodes'.tr(),
          compact: compact,
          onTap: () => _openPanel(_SidePanel.episodes),
        );
      case 'shader':
        if (!_roomForExtras) return null;
        if (!(_controller?.supportsShaders ?? false)) return null;
        return PlayerControlFace(
          id: id,
          icon: Icons.auto_awesome_rounded,
          semanticLabel: name,
          label: _shaderPreset.isOff
              ? 'general.off'.tr()
              : _shaderPreset.labelKey.tr(),
          active: !_shaderPreset.isOff,
          onTap: _openShaderSheet,
        );
      case 'fit':
        if (!_roomForExtras) return null;
        return PlayerControlFace(
          id: id,
          icon: _fitIcon(_fit),
          symbol: _fitSymbol(_fit),
          semanticLabel: name,
          label: _fitLabel(_fit),
          // Cycles. There are three fits, the button is already showing which
          // one is on, and it changes under the finger — so a sheet listing
          // three radio buttons was a modal over the video to answer a question
          // the button itself answers. No toast either: the label IS the
          // feedback, and a snackbar repeating it is one message too many.
          onTap: () => _cycleFit(toast: false),
        ).withMenu(_nativeBars ? _fitMenu : null);
      case 'sleep':
        if (!_roomForExtras || _isLive) return null;
        return _sleepFace(label: _sleepValueLabel);
      case 'party':
      case 'pip':
      case 'download':
        // Phone only in this row: a television reaches all three from its own
        // top bar, and rendering them here as well is the duplication the
        // `&& !isTvPlatform` guards used to prevent.
        if (isTvPlatform || isDesktopPlatform) return null;
        return _topBarFace(id);
      default:
        // No live value to print, so the icon form is the honest one and the
        // top bar already builds it.
        return _topBarFace(id);
    }
  }

  /// The controls for [slot], in the viewer's order, minus the ones that cannot
  /// exist right now.
  List<Widget> _controlsFor(PlayerControlSlot slot, {required bool topBar}) => [
    for (final face in _facesFor(slot, topBar: topBar))
      topBar ? _flutterIcon(face) : _flutterBottom(face),
  ];

  List<PlayerControlFace> _facesFor(
    PlayerControlSlot slot, {
    required bool topBar,
  }) {
    // A television's top bar is where the D-pad lands first and a desktop
    // window has its own row; the editor is a phone screen and must not govern
    // either. They render the shipped arrangement instead — which is also why
    // the defaults are worth keeping correct rather than treating as a seed.
    final layout = _layoutDrivesBars
        ? _layout
        : PlayerControlsLayout.bigScreen();
    // One place decides the hoist, so a control can never be drawn on both
    // bars or on neither: the bottom row drops whatever went up, and the top
    // bar takes it on the end.
    final lifted = _hoisted;
    final ids = <String>[
      for (final id in layout.of(slot))
        if (topBar || !lifted.contains(id)) id,
      if (topBar && slot == PlayerControlSlot.topBar) ...lifted,
    ];
    return [
      for (final id in ids) ?(topBar ? _topBarFace(id) : _bottomFace(id)),
    ];
  }

  /// A landscape phone has room the portrait one does not, so it shows more.
  ///
  /// Aspect, sleep timer and cast are playback-time decisions — you make them
  /// while watching, not before — but they lived only in the settings sheet,
  /// two taps deep, on the surface with the most spare width in the app. In
  /// portrait they stay in the sheet, where the row has no room for them.
  bool get _roomForExtras =>
      !isTvPlatform && !isDesktopPlatform && !_isPortrait;

  /// The live readout, or nothing when it is switched off.
  ///
  /// Rebuilt from the controller's own notifier so the buffer and position
  /// rows move; everything else on the panel is steady between loads.
  Widget _buildPlayerInfoOverlay() {
    // A panel sized for the full player; in the small one it would cover the
    // picture.
    if (!_showPlayerInfo || _compact) return const SizedBox.shrink();
    final c = _controller;
    if (c == null) return const SizedBox.shrink();
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: c,
      builder: (_, value, _) {
        final source =
            _currentSourceIndex >= 0 &&
                _currentSourceIndex < _videoSources.length
            ? _videoSources[_currentSourceIndex]
            : null;
        final buffered = value.buffered.isEmpty
            ? Duration.zero
            : value.buffered.last.end;
        return _PlayerInfoOverlay(
          rows: PlaybackReadout.rows(
            videoWidth: value.size.width.round(),
            videoHeight: value.size.height.round(),
            position: value.position,
            duration: value.duration,
            bufferedTo: buffered,
            playbackSpeed: value.playbackSpeed,
            isLive: _isLive,
            isBuffering: value.isBuffering,
            engineId: resolvePlayerEngine().id,
            providerId: widget.args.provider,
            serverLabel: _currentServer,
            mediaType: _mediaType,
            source: source,
            streamUrl: _publicUrl,
            fields: _infoFields,
          ),
          onClose: () => setState(() => _showPlayerInfo = false),
          top: _isPortrait ? _kPortraitTitleTop + 26 : 56,
        );
      },
    );
  }

  Widget _buildBottomBar(
    PlayerController c,
    bool hasEpisodes,
    bool hasServers,
    bool hasQualities,
  ) {
    final hasNext = hasEpisodes && _hasNextEpisode;
    final hasPrev = hasEpisodes && _hasPrevEpisode;

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: _holdsControls(
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Its own layer: the thumb moves on every playhead tick and on
                // every drag event (120 Hz on a Samsung S22), and without a
                // boundary each of those repainted the whole controls overlay —
                // scrim, title, every icon and its text shadow — not the bar.
                _fadeFlutter(
                  RepaintBoundary(
                    child: ValueListenableBuilder<double?>(
                      valueListenable: _sliderDragValue,
                      builder: (_, dragVal, _) {
                        return ValueListenableBuilder<VideoPlayerValue>(
                          valueListenable: c,
                          builder: (_, value, _) {
                            // Faded out, nothing below this line is on screen —
                            // but the engine ticks ten times a second and the
                            // bar is mounted unconditionally, hidden only by an
                            // IgnorePointer and a FadeTransition. FadeTransition
                            // stops PAINTING at opacity 0; it does not stop
                            // building. So the Slider, its theme, the buffered
                            // range lookup, both duration label strings, the
                            // LayoutBuilder and the reaction heatmap were rebuilt
                            // on every tick for the whole time nobody was looking
                            // at them.
                            //
                            // Handed back is the widget the last visible build
                            // produced, not a box of a guessed height: an
                            // identical widget instance short-circuits
                            // Element.updateChild without descending, so the row
                            // keeps the exact layout it had and the fade-in has
                            // nothing to relayout. A guessed SizedBox would have
                            // had to match three different bars — the touch
                            // Slider, the TV bar and the live bar — and any
                            // mismatch is a jump at the moment the controls come
                            // back, which is the very thing being fixed here.
                            if (!_controlsVisible &&
                                _controlsAnimation.isDismissed) {
                              final resting = _restingSeekRow;
                              if (resting != null) return resting;
                            }
                            if (_isLive) {
                              return _restingSeekRow = _buildLiveBar();
                            }
                            final duration = value.duration.inMilliseconds == 0
                                ? Duration.zero
                                : value.duration;
                            final maxMs = duration.inMilliseconds
                                .toDouble()
                                .clamp(1.0, double.infinity);
                            // Three sources, in order of how much they know
                            // about where the playhead is meant to be: the
                            // finger on the bar, then the seek the engine has
                            // been asked for and has not confirmed, then the
                            // playhead itself. The middle one is what used to be
                            // missing — the bar fell straight through to a
                            // position AVPlayer was still polling from before
                            // the seek, which is the backwards snap, and the
                            // real landing arriving later is the forward jump.
                            final pending = c.pendingSeekTarget;
                            final sliderVal =
                                dragVal ??
                                pending?.inMilliseconds.toDouble() ??
                                (duration.inMilliseconds == 0
                                    ? 0.0
                                    : value.position.inMilliseconds
                                          .clamp(0, duration.inMilliseconds)
                                          .toDouble());
                            final displayPos = dragVal != null
                                ? Duration(milliseconds: dragVal.toInt())
                                : pending ?? value.position;

                            return _restingSeekRow = Row(
                              children: [
                                IgnorePointer(
                                  child: Text(
                                    _positionLabel(displayPos, duration),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      shadows: _kControlShadow,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: _buildSeekBar(
                                    value: value,
                                    sliderVal: sliderVal.clamp(0.0, maxMs),
                                    maxMs: maxMs,
                                    scrubbing: dragVal != null,
                                    previewPosition: displayPos,
                                  ),
                                ),
                                IgnorePointer(
                                  child: Text(
                                    _formatDuration(duration),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      shadows: _kControlShadow,
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
                // The seek bar's box is as tall as its overlay (32 pt) and the
                // 4 pt track sits in the middle of it, so there are only 14 pt
                // of slider below the line you can see — and then, four points
                // later, a row of 44 pt buttons. A grab that lands a little low
                // on a 4 pt line in landscape did not miss harmlessly: it hit
                // subtitles, speed or lock. Twelve points turns that near-miss
                // into nothing happening, which is the right outcome for a
                // gesture that was aimed at the bar.
                const SizedBox(height: 12),
                if (isDesktopPlatform)
                  _buildDesktopControlRow(
                    c,
                    hasEpisodes,
                    hasServers,
                    hasQualities,
                    hasPrev,
                    hasNext,
                  )
                else
                  // Centred, not spread to the edges — see PlayerBottomControlRow
                  // for why. This row reached that shape the long way round: a
                  // bare Row in a scroll view left a 844pt landscape phone with
                  // six buttons in its leftmost 540pt, spaceBetween fixed the
                  // dead third by pushing the two groups into the two corners,
                  // and the corners are what the viewer is complaining about now.
                  Builder(
                    builder: (context) {
                      final left = _facesFor(
                        PlayerControlSlot.bottomLeft,
                        topBar: false,
                      );
                      final rightAll = _facesFor(
                        PlayerControlSlot.bottomRight,
                        topBar: false,
                      );
                      return LayoutBuilder(
                        builder: (context, box) {
                          // Portrait keeps what fits and drops the rest.
                          //
                          // Icon-only, the row still wants more than a phone has
                          // sideways, so its tail lived past the right edge of a scroll
                          // view with no scrollbar — present, and invisible. The
                          // controls that do not fit are reachable from the top bar and
                          // the settings sheet; a row that runs off the screen is not a
                          // place to put anything.
                          final right = !_compactBottomBar
                              ? rightAll
                              : rightAll
                                    .take(
                                      _fittingControls(
                                        box.maxWidth,
                                        left.length,
                                      ),
                                    )
                                    .toList();
                          final flutter = MediaGlassLayer(
                            child: PlayerBottomControlRow(
                              leading: [
                                for (final f in left) _flutterBottom(f),
                              ],
                              trailing: [
                                for (final f in right) _flutterBottom(f),
                              ],
                            ),
                          );
                          if (!_nativeBars || left.length + right.length == 0) {
                            return _fadeFlutter(flutter);
                          }
                          final trailingGroup = left.isEmpty ? 0 : 1;
                          return Center(
                            child: NativeGlassBar(
                              look: NativeBarLook.capsule,
                              shown: _controlsVisible,
                              accent: AppColors.primary,
                              onMenuOpen: _nativeMenuOpened,
                              onMenuClose: _nativeMenuClosed,
                              items: [
                                for (final f in left) f.toNative(),
                                for (final f in right)
                                  f.toNative(group: trailingGroup),
                              ],
                              // Too long even tightened: the Flutter row,
                              // which scrolls.
                              fallback: (_) => _fadeFlutter(flutter),
                            ),
                          );
                        },
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLiveBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          const _LiveDot(),
          const SizedBox(width: 7),
          Text(
            'player.live'.tr(),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
            ),
          ),
          const Spacer(),
          // Only when the channel is identified — a live stream reached any
          // other way has no guide to ask for.
          if ((widget.args.liveChannelId ?? '').isNotEmpty) ...[
            _BottomTextButton(
              icon: Icons.calendar_month_rounded,
              label: 'player.guide'.tr(),
              enabled: true,
              onTap: () => LiveGuideSheet.show(
                context,
                channelId: widget.args.liveChannelId!,
                channelName: widget.args.title,
              ),
            ),
            const SizedBox(width: 6),
          ],
          _BottomTextButton(
            icon: Icons.fiber_manual_record_rounded,
            label: 'player.go_live'.tr(),
            enabled: true,
            onTap: () {
              final c = _controller;
              if (c == null || !c.value.isInitialized) return;
              final end = c.value.duration;
              if (end > Duration.zero) _seekTo(end);
              c.play();
            },
          ),
        ],
      ),
    );
  }
}

/// Upright, the top bar is all buttons and the title has a line of its own
/// under them.
const double _kPortraitTitleTop = 58;
