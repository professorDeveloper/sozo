// ignore_for_file: invalid_use_of_protected_member
part of 'player_page.dart';

/// The gain the player must add on top of a system volume that came back
/// quantised, bounded by [maxGain] — what the engine can actually do.
///
/// Android's AudioManager has fifteen steps on most phones and seven on some,
/// and `setStreamVolume` takes an integer, so MainActivity rounds the swipe's
/// continuous value to the nearest fifteenth: roughly a third of the travel
/// produced no audible change at all while the overlay slid smoothly and said
/// otherwise. iOS drives an MPVolumeView slider with the raw float, so it has
/// far less to make up — and it is not asked, because its reply is the level
/// it was at before the change rather than after; see [_setSystemVolume].
///
/// [applied] is where the platform says it actually landed, which is the only
/// place the step count is known at all. Below the step this attenuates, which
/// every backend can do. Above it the correction wants amplification, which
/// only libmpv offers — [PlayerController.maxVolume] is 1.5 there and 1.0 on
/// the native backends, so pass that and the half-step that cannot be
/// recovered simply stays, which is what happens today for the whole step.
double systemVolumeGain(double wanted, double applied, {double maxGain = 1.0}) {
  if (!applied.isFinite || applied <= 0 || wanted <= 0) return 1.0;
  return (wanted / applied)
      .clamp(0.0, maxGain < 1.0 ? 1.0 : maxGain)
      .toDouble();
}

extension _PlayerPip on _PlayerPageState {
  Future<void> _loadSystemControlValues() async {
    try {
      final results = await Future.wait([
        _systemControlsChannel.invokeMethod<double>('getBrightness'),
        _systemControlsChannel.invokeMethod<double>('getVolume'),
      ]);
      _brightness = (results[0] ?? _brightness).clamp(0.0, 1.0).toDouble();
      _volume = (results[1] ?? _volume).clamp(0.0, 1.0).toDouble();
      // Read straight from the system, so whatever remainder an earlier
      // session's swipe left inside the player no longer belongs to it.
      _setPlayerGain(1.0);
    } catch (_) {}
  }

  Future<void> _onPipMethodCall(MethodCall call) async {
    if (call.method == 'onPipModeChanged') {
      if (mounted) _onAndroidPipMode((call.arguments as Map?) ?? const {});
      return;
    }
    if (call.method != 'onPipAction') return;
    final action = call.arguments;
    if (action is! String) return;
    switch (action) {
      case 'play_pause':
        if (_partyBlockLocal()) return;
        _togglePlay();
        _refreshPipActions();
      case 'rewind':
        if (_partyBlockLocal()) return;
        _seekRelative(-_seekStep);
      case 'forward':
        if (_partyBlockLocal()) return;
        _seekRelative(_seekStep);
      case 'prev':
        if (_partyBlockEpisodeNav()) return;
        // The SERIES bounds, not the loaded page's: at the top of page two
        // `_episodeIndex - 1` is -1, and _loadEpisode pages back across it.
        if (_hasPrevEpisode) _loadEpisode(_episodeIndex - 1);
      case 'next':
        if (_partyBlockEpisodeNav()) return;
        if (widget.args.isSerial && _hasNextEpisode) {
          _loadEpisode(_episodeIndex + 1);
        }
    }
  }

  Future<void> _refreshPipActions() async {
    if (!isAndroidPlatform) return;
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    try {
      await _pipChannel.invokeMethod('updatePiPActions', {
        'isPlaying': c.value.isPlaying,
        'hasPrev': widget.args.isSerial && _hasPrevEpisode,
        'hasNext': widget.args.isSerial && _hasNextEpisode,
        'seekSeconds': _seekSeconds,
        'labels': {
          'play': 'player.play'.tr(),
          'pause': 'player.pause'.tr(),
          'rewind': 'player.rewind_by'.tr(args: ['$_seekSeconds']),
          'forward': 'player.forward_by'.tr(args: ['$_seekSeconds']),
          'prev': 'player.previous'.tr(),
          'next': 'player.next_episode'.tr(),
        },
      });
    } catch (_) {}
  }

  Future<void> _enterPip() async {
    if (isIosPlatform) return _enterIosPip();
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    try {
      final (w, h) = pipAspect(c.value.size);
      await _refreshPipActions();
      if (!mounted) return;
      // Where the video sits on screen, so the system can cut the window out
      // of the picture itself. Read here rather than on the native side, which
      // cannot see a Flutter layout.
      final rect = pipSourceRect(View.of(context).physicalSize, c.value.size);
      // Marked before asking, so the lifecycle callbacks fired while the
      // window shrinks do not read as leaving the app and pause it.
      _pipTracker.beginEnter();
      _isPip = true;
      // The activity's own params: the transport actions and the source rect
      // the `floating` plugin never sent, so the button's animation morphs out
      // of the video the way pressing Home does. A device without
      // picture-in-picture answers false, which is also what the old
      // `isPipAvailable` check was for.
      final entered =
          await _pipChannel.invokeMethod<bool>('enterPip', {
            'numerator': w,
            'denominator': h,
            if (rect != null)
              'sourceRect': [
                rect.left.round(),
                rect.top.round(),
                rect.right.round(),
                rect.bottom.round(),
              ],
          }) ??
          false;
      if (entered) {
        if (!mounted) return;
        setState(() {
          _isPip = true;
          _controlsVisible = false;
          _hideTimer?.cancel();
          _panel = _SidePanel.none;
        });
        _controlsAnimation.reverse();
      } else {
        _rollBackPipEntry();
      }
    } catch (_) {
      _rollBackPipEntry();
    }
  }

  void _rollBackPipEntry() {
    _pipTracker.enterFailed();
    if (!mounted) return;
    setState(() => _isPip = false);
  }

  /// iOS: the episode goes to a native player the system can float — the
  /// in-app one draws through a Flutter texture no PiP controller can take —
  /// at the same second and speed. [_onIosPipCall] picks it back up.
  Future<void> _enterIosPip() async {
    final c = _controller;
    final url = _videoUrl;
    if (c == null || !c.value.isInitialized || url == null || url.isEmpty) {
      return;
    }
    final wasPlaying = c.value.isPlaying;
    final position = _placeNow.inMilliseconds;
    _awayUrl = url;
    await c.pause();
    if (!mounted) return;
    _hideTimer?.cancel();
    setState(() {
      _isPip = true;
      _controlsVisible = false;
      _panel = _SidePanel.none;
    });
    _controlsAnimation.reverse();
    var ok = false;
    try {
      ok =
          await _iosPipChannel.invokeMethod<bool>('start', {
            'url': url,
            'headers': _headers,
            'positionMs': position,
            'rate': c.value.playbackSpeed,
          }) ??
          false;
    } catch (_) {}
    if (ok || !mounted) return;
    _endIosPip();
    if (wasPlaying) unawaited(c.play());
    _toast('player.pip_unavailable'.tr());
  }

  /// iOS's floating window is up, whether over this page or over another app.
  bool get _iosPipUp => isIosPlatform && _isPip && !_compact;

  Future<void> _onIosPipCall(MethodCall call) async {
    final c = _controller;
    if (!mounted || c == null) return;
    final args = (call.arguments as Map?) ?? const {};
    final at = Duration(
      milliseconds: (args['positionMs'] as num?)?.toInt() ?? 0,
    );
    final ours = at > Duration.zero && _awayUrl == _videoUrl;
    switch (call.method) {
      case 'progress':
        // The player here stands still meanwhile, and the app may well be
        // closed from under the window.
        if (!ours) return;
        _noteMoved(at);
        _awayAt = at;
        _saveHistory(notify: false);
      case 'failed':
        _endIosPip();
        await _bringBack(c, _awayAt);
      case 'stopped':
        _endIosPip();
        await _bringBack(c, ours ? at : _awayAt);
        // Back in the app it plays on if it was playing; closed from the
        // window it stays paused, as the system player left it.
        if (mounted && args['playing'] == true && args['restored'] == true) {
          _resumeAfterPause = true;
          _resumeOnceUnlocked();
        }
    }
  }

  /// The picture is here again, and [at] is where it got to elsewhere.
  Future<void> _bringBack(PlayerController c, Duration? at) async {
    if (at == null) return;
    _awayAt = at;
    _saveHistory(notify: false);
    _noteMoved(at);
    try {
      await c.seekTo(at);
    } catch (e) {
      _plog('seek after coming back failed: $e', level: LogLevel.warn);
    } finally {
      _awayAt = null;
    }
  }

  void _endIosPip() {
    _leftUnderIosPip = false;
    _mediaGate.reset();
    setState(() {
      _isPip = false;
      _controlsVisible = true;
    });
    _controlsAnimation.forward();
    _scheduleHide();
  }

  /// Brings the picture back from the floating window; `stopped` does the
  /// rest.
  Future<void> _takeBackIosPip() async {
    var up = false;
    try {
      up = await _iosPipChannel.invokeMethod<bool>('stop') ?? false;
    } catch (_) {}
    if (!up && mounted && _iosPipUp) _endIosPip();
  }

  /// What the page shows while its picture floats: without it the viewer
  /// was left with a still frame and no way out but the window's own button.
  Widget _buildIosPipCard() => Material(
    color: Colors.black,
    child: InkWell(
      onTap: _takeBackIosPip,
      child: Stack(
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.picture_in_picture_alt_rounded,
                    size: 44,
                    color: Colors.white70,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'player.pip_active'.tr(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    decoration: const ShapeDecoration(
                      color: Colors.white,
                      shape: StadiumBorder(),
                    ),
                    child: Text(
                      'player.pip_return'.tr(),
                      style: const TextStyle(
                        color: Colors.black,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          PositionedDirectional(
            top: 0,
            start: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: _IconButton(
                  icon: Icons.arrow_back_ios_new_rounded,
                  onTap: _exit,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  /// The PiP button and the I key: the corner player when this page can go
  /// there, the always-on-top window otherwise.
  void _openMiniPlayer() {
    if (_canDock) {
      unawaited(_dockToCorner());
    } else {
      unawaited(_toggleDesktopMini());
    }
  }

  /// Whether this page can move into the corner player: anywhere but on a
  /// television, when it was opened through PlayerRoute (which keys it), and
  /// not while a television is playing it — the corner would only show the
  /// "playing on" card.
  bool get _canDock =>
      PlayerDock.supported && widget.key is GlobalKey && !_cast.isCasting;

  /// Desktop picture-in-picture, the long way round: the whole window becomes
  /// a small player above every other window, and back. The corner player
  /// ([_dockToCorner]) cannot float over other apps; this is how to watch
  /// over them.
  Future<void> _toggleDesktopMini() async {
    if (!isDesktopPlatform) return;
    // From the corner the way out is the full player first.
    if (_docked) return;
    if (_desktopMini) {
      setState(() {
        _desktopMini = false;
        _isPip = false;
      });
      _miniHover.value = false;
      await DesktopWindow.exitMini();
      if (_floatedFromDock) {
        _floatedFromDock = false;
        if (mounted) await _dockToCorner();
      }
      return;
    }
    final size = _controller?.value.size ?? Size.zero;
    final aspect = size.width > 0 && size.height > 0
        ? size.width / size.height
        : 16 / 9;
    _hideTimer?.cancel();
    setState(() {
      _desktopMini = true;
      _isPip = true;
      _controlsVisible = false;
      _panel = _SidePanel.none;
      if (_isFullscreen) _isFullscreen = false;
    });
    _controlsAnimation.reverse();
    await DesktopWindow.enterMini(aspect: aspect);
  }

  /// Switching to another app with a video playing floats it above that app,
  /// as Telegram does: the window becomes the small always-on-top player.
  /// It stays there until the viewer leaves it from its own controls, so a
  /// click on it to pause does not throw it back to full size. A paused
  /// video, a television playing it and the floating window itself are left
  /// alone.
  Future<void> _floatWhenLeaving() async {
    if (!isDesktopPlatform || _desktopMini || !mounted) return;
    final c = _controller;
    final displays = _isFullscreen ? await DesktopWindow.displayCount() : 1;
    if (!mounted ||
        !floatsWhenLeaving(
          playing:
              c != null &&
              identical(c, _controller) &&
              c.value.isInitialized &&
              c.value.isPlaying,
          casting: _cast.isCasting,
          dialogOpen: _systemDialogOpen,
          pinned: DesktopWindow.pinned.value,
          closing: DesktopWindow.closing,
          fullscreen: _isFullscreen,
          displays: displays,
        )) {
      return;
    }
    if (_docked) {
      // The floating window shows this page; from the corner it is a box in
      // another screen, so it comes back to its own route first.
      _expandFromDock();
      if (_docked) return;
      _floatedFromDock = true;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    await _toggleDesktopMini();
  }

  /// The corner player, Telegram-style. This page leaves the route stack and
  /// carries on, State and all, in a small box over whatever the viewer opens
  /// next. Nothing is handed over or rebuilt: the GlobalKey PlayerRoute gave
  /// this page moves it into PlayerDockHost in the same frame, so history
  /// ticks, auto-advance, subtitles, party sync and retries keep running as
  /// they were.
  Future<void> _dockToCorner() async {
    final key = widget.key;
    if (!_canDock || _docked || key is! GlobalKey) return;
    if (_desktopMini) await _toggleDesktopMini();
    if (!mounted) return;
    if (_isFullscreen) {
      _isFullscreen = false;
      unawaited(DesktopWindow.setFullscreen(false));
    }
    _hideTimer?.cancel();
    setState(() {
      _docked = true;
      _isPip = true;
      _controlsVisible = false;
      _panel = _SidePanel.none;
    });
    _controlsAnimation.reverse();
    _miniHover.value = false;
    _keyFocus.unfocus();
    // A save that notifies, unlike the five-second tick: Continue Watching on
    // the page under the corner should show this title now, not when it is
    // paused.
    _saveHistory();
    PlayerDock.instance.dock(
      key: key,
      args: widget.args,
      videoSize: _controller?.value.size ?? Size.zero,
    );
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/main');
    }
    if (_phoneDocked) _leaveScreen();
  }

  /// From the corner back to the full player, the same State again.
  void _expandFromDock() {
    if (!_docked || !PlayerDock.instance.expand()) return;
    setState(() {
      _docked = false;
      _isPip = false;
    });
    _miniHover.value = false;
    if (PlayerDock.onPhone) _takeScreenBack();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _keyFocus.requestFocus();
      _revealControlsForHover();
    });
  }

  /// Closes the corner player; dispose saves history and stops the stream.
  void _closeDock() => unawaited(PlayerDock.instance.close());

  /// A new episode or rendition can change the picture's shape, and the
  /// corner box follows it. After the frame: the dock notifies its host,
  /// which must not happen during this page's build.
  void _reportDockAspect() {
    final size = _controller?.value.size;
    if (size == null || size.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _docked) PlayerDock.instance.reportVideoSize(size);
    });
  }

  /// The small player's own controls, shown while the pointer is over it —
  /// in the always-on-top window and in the corner player alike. Play or
  /// pause in the middle with the neighbouring episodes either side, the
  /// title and the way back to the full player along the top (and, in the
  /// corner, closing it), and a timeline to click along the bottom. The rest
  /// is a handle: in the always-on-top window it moves the OS window, in the
  /// corner it moves the corner player.
  Widget _buildDesktopMiniOverlay() {
    if (_phoneDocked) return _buildPhoneDock();
    final c = _controller;
    final inApp = _docked;
    Widget round(
      IconData icon,
      String tip,
      VoidCallback? onTap, {
      double size = 18,
    }) => Tooltip(
      message: tip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.55),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(7),
            child: Icon(
              icon,
              // Dimmed rather than absent at either end of a season, so the
              // row does not shift under the pointer.
              color: Colors.white.withValues(alpha: onTap == null ? 0.38 : 1),
              size: size,
            ),
          ),
        ),
      ),
    );
    const scrim = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x99000000), Color(0x22000000), Color(0x99000000)],
        ),
      ),
    );
    final dock = PlayerDock.instance;
    final controls = MouseRegion(
      onEnter: (_) => _miniHover.value = true,
      onHover: (_) => _miniHover.value = true,
      onExit: (_) => _miniHover.value = false,
      child: ValueListenableBuilder<bool>(
        valueListenable: _miniHover,
        builder: (context, hover, _) {
          // Loading or failed, the controls stay up: closing or going back to
          // the full player — where Try again and the other sources are — are
          // the useful moves then.
          final show = hover || _initializing || _errorMessage != null;
          return AnimatedOpacity(
            opacity: show ? 1 : 0,
            duration: const Duration(milliseconds: 160),
            child: IgnorePointer(
              ignoring: !show,
              child: LayoutBuilder(
                builder: (context, box) {
                  final roomy = box.maxWidth >= 320;
                  final episodes = _affordances.hasEpisodes;
                  // Neighbouring episodes outrank the ten-second steps when
                  // there is room for only one pair; the arrow keys still step.
                  final steps = !episodes || box.maxWidth >= 360;
                  final gap = SizedBox(width: roomy ? 14 : 8);
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      if (inApp)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanStart: (_) => dock.dragStart(),
                          onPanUpdate: (d) => dock.dragBy(d.delta),
                          onPanEnd: (d) =>
                              dock.dragEnd(d.velocity.pixelsPerSecond),
                          onPanCancel: () {
                            if (dock.dragging) dock.dragEnd(Offset.zero);
                          },
                          child: scrim,
                        )
                      else
                        // Not DragToMoveArea: its double click maximises,
                        // and here that means the full window again.
                        GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onPanStart: (_) => DesktopWindow.startDragging(),
                          child: scrim,
                        ),
                      Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (episodes) ...[
                              round(
                                Icons.skip_previous_rounded,
                                'player.previous'.tr(),
                                _hasPrevEpisode
                                    ? () => _partyEpisodeNav(_episodeIndex - 1)
                                    : null,
                              ),
                              gap,
                            ],
                            if (steps) ...[
                              round(
                                Icons.fast_rewind_rounded,
                                'player.rewind_by'.tr(args: ['$_seekSeconds']),
                                () => _seekRelative(-_seekStep),
                              ),
                              gap,
                            ],
                            if (c != null)
                              ListenableBuilder(
                                listenable: c,
                                builder: (_, _) => round(
                                  c.value.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  c.value.isPlaying
                                      ? 'player.pause'.tr()
                                      : 'player.play'.tr(),
                                  _togglePlay,
                                  size: 30,
                                ),
                              ),
                            if (steps) ...[
                              gap,
                              round(
                                Icons.fast_forward_rounded,
                                'player.forward_by'.tr(args: ['$_seekSeconds']),
                                () => _seekRelative(_seekStep),
                              ),
                            ],
                            if (episodes) ...[
                              gap,
                              round(
                                Icons.skip_next_rounded,
                                'player.next_episode'.tr(),
                                _hasNextEpisode
                                    ? () => _partyEpisodeNav(_episodeIndex + 1)
                                    : null,
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (inApp)
                        Positioned(
                          top: 6,
                          left: 6,
                          child: round(
                            Icons.close_rounded,
                            'general.close'.tr(),
                            _closeDock,
                          ),
                        ),
                      if (roomy)
                        Positioned(
                          left: 48,
                          right: 48,
                          top: 14,
                          child: Text(
                            _episodeTitle(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              shadows: _kControlShadow,
                            ),
                          ),
                        ),
                      Positioned(
                        top: 6,
                        right: 6,
                        child: round(
                          Icons.open_in_full_rounded,
                          'player.mini_restore'.tr(),
                          inApp ? _expandFromDock : _toggleDesktopMini,
                        ),
                      ),
                      if (c != null && !_isLive)
                        Positioned(
                          left: 10,
                          right: 10,
                          bottom: 6,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (roomy)
                                ListenableBuilder(
                                  listenable: c,
                                  builder: (_, _) => Text(
                                    '${_formatDuration(c.value.position)}'
                                    ' / ${_formatDuration(c.value.duration)}',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                      shadows: _kControlShadow,
                                    ),
                                  ),
                                ),
                              _MiniSeekBar(controller: c, onSeek: _seekTo),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    );
    return Positioned.fill(
      // In the corner the page's text is scaled down with the box (see
      // PlayerDockHost); these few labels are the controls' own, and they
      // stay readable at any size.
      child: inApp
          ? MediaQuery.withClampedTextScaling(
              minScaleFactor: 1,
              child: controls,
            )
          : controls,
    );
  }

  Future<void> _startup() async {
    final sw = Stopwatch()..start();
    _plog('startup — entering fullscreen');
    await _enterFullscreen();
    _plog('fullscreen ready in ${sw.elapsedMilliseconds}ms');
    if (!mounted) return;

    // The engine question is asked BEFORE this page is pushed — see
    // confirmPlayerEngine. It used to be asked here, which put a modal over a
    // player showing nothing: a black rectangle with a question on top, which
    // reads as the video having failed rather than as a choice being offered.
    await _bootstrap();
  }

  Future<void> _enterFullscreen() async {
    // No wakelock here. Entering the player is not watching: resolution can
    // take half a minute and the viewer may never press play. _syncWakelock
    // takes the hold when the picture actually starts moving.
    if (isDesktopPlatform) return;
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    try {
      await AppOrientation.set(
        _isPortrait
            ? [DeviceOrientation.portraitUp]
            : [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ],
      );
    } catch (_) {}
  }

  Future<void> _toggleFullscreen() async {
    if (!isDesktopPlatform) return;
    final next = !_isFullscreen;
    _pointerOnControls = false;
    if (mounted) setState(() => _isFullscreen = next);
    await DesktopWindow.setFullscreen(next);
  }

  Future<void> _toggleOrientation() async {
    _isPortrait = !_isPortrait;
    try {
      if (_isPortrait) {
        await AppOrientation.set([DeviceOrientation.portraitUp]);
      } else {
        await AppOrientation.set([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      }
    } catch (_) {}
    setState(() {});
  }

  Future<void> _restoreSystemUi() async {
    _isPortrait = false;
    if (isDesktopPlatform) {
      if (_isFullscreen) {
        _isFullscreen = false;
        await DesktopWindow.setFullscreen(false);
      }
      // Only this page's hold: a download on this machine may still need the
      // screen awake after the player closes.
      _wakelockHeld = false;
      await WakelockHolds.release(this);
      return;
    }
    _brightnessKeeper.onExit();
    unawaited(SystemControls.resetBrightness());
    // Closed from the corner, the screen is already the app's, and the page
    // on it may have asked for something else since (the reader hides the
    // bars).
    if (!_docked) await _restoreAppScreen();
    _wakelockHeld = false;
    await WakelockHolds.release(this);
  }

  Future<void> _restoreAppScreen() async {
    try {
      await SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: SystemUiOverlay.values,
      );
      await AppOrientation.set([DeviceOrientation.portraitUp]);
    } catch (_) {}
  }

  /// A swipe asks for a new level on every touch sample — 120 a second on a
  /// fast panel — and each call was a window relayout or an AudioManager IPC
  /// on the thread that draws the next frame. The first goes at once, then at
  /// most one per 50 ms; the trailing call lands wherever the finger stopped.
  void _pushSystemLevels({bool brightness = false, bool volume = false}) {
    _brightnessDirty |= brightness;
    _volumeDirty |= volume;
    if (_systemLevelTimer?.isActive ?? false) return;
    _flushSystemLevels();
    _systemLevelTimer = Timer(const Duration(milliseconds: 50), () {
      if (mounted) _flushSystemLevels();
    });
  }

  void _flushSystemLevels() {
    if (_brightnessDirty) {
      _brightnessDirty = false;
      unawaited(_setSystemBrightness(_brightness));
    }
    if (_volumeDirty) {
      _volumeDirty = false;
      unawaited(_setSystemVolume(_volume));
    }
  }

  Future<void> _setSystemBrightness(double value) async {
    _brightnessKeeper.userSet(value);
    try {
      await _systemControlsChannel.invokeMethod<double>('setBrightness', {
        'value': value,
      });
    } catch (_) {}
  }

  Future<void> _setSystemVolume(double value) async {
    final wanted = value.clamp(0.0, 1.0).toDouble();
    try {
      // The reply is where the platform actually landed, which on Android is
      // the swipe's value rounded to one of fifteen steps. Whatever is left
      // over inside the step the player makes up itself; see
      // [systemVolumeGain] for why that is the only way to find the step size
      // from here.
      final applied = await _systemControlsChannel.invokeMethod<double>(
        'setVolume',
        {'value': wanted},
      );
      // Android only, because only Android's reply is the truth: MainActivity
      // calls setStreamVolume and then reads the level straight back, while
      // SystemControls.swift moves the MPVolumeView slider a run loop turn
      // LATER and answers with AVAudioSession.outputVolume as it was BEFORE
      // the change. Correcting against that would attenuate the player by the
      // size of the swipe itself.
      if (applied == null || !isAndroidPlatform) return;
      _setPlayerGain(
        systemVolumeGain(
          wanted,
          applied,
          maxGain: _controller?.maxVolume ?? 1.0,
        ),
      );
    } catch (_) {}
  }

  /// Puts [gain] on the player's own volume knob, the one the audio-focus duck
  /// also writes.
  ///
  /// Kept in a field because of that: [_onAudioFocusEvent] multiplies its duck
  /// and its release by it, so a notification arriving mid-film does not wipe
  /// the remainder and leave the film half a step louder than the overlay
  /// says. Only pushed when it has actually moved — a volume swipe asks for a
  /// new level 120 times a second and most of those land in the same step.
  void _setPlayerGain(double gain) {
    if ((gain - _volumeGain).abs() < 0.001) return;
    _volumeGain = gain;
    final c = _controller;
    if (c != null && c.value.isInitialized) unawaited(c.setVolume(gain));
  }
}
