// ignore_for_file: invalid_use_of_protected_member
part of 'player_page.dart';

/// The desktop player's mouse: what a click, the wheel, a right click and a
/// resting pointer do. The decisions are in desktop_mouse.dart, the gestures
/// in DesktopVideoMouse; this is what they reach.
extension _PlayerDesktop on _PlayerPageState {
  Widget _wrapMouse(Widget child) {
    if (!isDesktopPlatform) return child;
    final panel = _panelOwnsGesture;
    return DesktopVideoMouse(
      controlsShown: _controlsVisible,
      hidePointer: !_controlsVisible && !_compact,
      onMove: _revealControlsForHover,
      onLeave: _onPointerLeft,
      onClickInstead: _clickInstead,
      onTogglePlay: _clickToPlay,
      onTouchTap: _compact ? null : _toggleControls,
      onDoubleClick: _docked
          ? _expandFromDock
          : _desktopMini
          ? _toggleDesktopMini
          : _toggleFullscreen,
      onVolumeSteps: panel || _docked ? null : _onWheelVolume,
      onMenu: _compact || _locked
          ? null
          : (at) => _menuKey.currentState?.openAt(at),
      // The player hides the title strip, so the picture is the handle.
      onDragWindow: panel || _compact || _isFullscreen
          ? null
          : DesktopWindow.startDragging,
      onHoldStart: panel || _controlsVisible ? null : _onLongPressStart,
      onHoldEnd: _locked || _compact ? null : _onLongPressEnd,
      child: child,
    );
  }

  bool _clickInstead() {
    if (_locked) {
      _showLockPill();
      return true;
    }
    if (_panelOwnsGesture) {
      _closePanel();
      return true;
    }
    return false;
  }

  void _clickToPlay() {
    if (_initializing || _errorMessage != null) return;
    _togglePlay();
  }

  void _onPointerLeft() {
    _pointerOnControls = false;
    _idle.poke();
  }

  /// Keeps the controls up while the mouse rests on them. On a real move, not
  /// on entering: going full screen from its own button leaves the mouse where
  /// the bar now is, and that must not hold the bar up for the whole film.
  Widget _holdsControls(Widget child) => isDesktopPlatform
      ? MouseRegion(
          opaque: false,
          hitTestBehavior: HitTestBehavior.translucent,
          onHover: (_) => _pointerOnControls = true,
          onExit: (_) => _pointerOnControls = false,
          child: child,
        )
      : child;

  bool _mayHideControls() {
    final c = _controller;
    return controlsMayHide(
      playing: c != null && c.value.isPlaying,
      panelOpen: _panel != _SidePanel.none,
      menuOpen: _menuOpen || ModalRoute.of(context)?.isCurrent == false,
      pointerOnControls: _pointerOnControls,
      dragging: _seekBarDragging.value || _scrub.value != null,
    );
  }

  void _hideControlsNow() {
    if (!mounted || !_controlsVisible) return;
    setState(() => _controlsVisible = false);
    _controlsAnimation.reverse();
  }

  // ── window ────────────────────────────────────────────────────────────────

  /// The OS left or took full screen by itself (the green button, the caption
  /// buttons, the way back from the mini window).
  void _onWindowFullscreen() {
    final now = DesktopWindow.fullscreen.value;
    if (!mounted || _compact || _isFullscreen == now) return;
    setState(() => _isFullscreen = now);
  }

  /// The window is closing and `dispose` will not run: quiet first, then the
  /// place in the film, the volume and the way it reaches the other devices.
  Future<void> _saveBeforeClose() async {
    if (!mounted) return;
    _saveVolumeNow();
    _saveHistory();
    final c = _controller;
    if (c != null) unawaited(c.pause().catchError((_) {}));
    await _historyWrite;
    await getIt<HistorySyncService>().sync();
  }

  // ── volume ────────────────────────────────────────────────────────────────

  void _onWheelVolume(int steps) {
    // Off a round step first, so 72% goes to 75% and not to 77%.
    final from = (_volume / WheelVolume.step).round() * WheelVolume.step;
    _setPlayerVolume(from + steps * WheelVolume.step);
    _showVolumeNote();
  }

  /// The level beside the picture, for the wheel and the keys: with the
  /// controls hidden nothing else says what changed.
  void _showVolumeNote() {
    if (!isDesktopPlatform) return;
    _swipeIndicator.value = _SwipeIndicator(_SwipeType.volume, _volume);
    _volumeNoteTimer?.cancel();
    _volumeNoteTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted && _swipeIndicator.value?.type == _SwipeType.volume) {
        _swipeIndicator.value = null;
      }
    });
  }

  /// Written once the hand has stopped: a drag of the slider is a hundred
  /// levels, and each used to be two writes to disk.
  void _saveVolumeSoon() {
    _volumeSave?.cancel();
    _volumeSave = Timer(const Duration(milliseconds: 600), _saveVolumeNow);
  }

  void _saveVolumeNow() {
    if (_volumeSave == null) return;
    _volumeSave?.cancel();
    _volumeSave = null;
    unawaited(
      _hive.saveDesktopVolume(_desktopVolume.level, _desktopVolume.muted),
    );
  }

  // ── subtitles ─────────────────────────────────────────────────────────────

  /// The C key: off, and back to the same track.
  void _toggleSubtitles() {
    final c = _controller;
    final embedded = c?.activeSubtitleTrackId;
    if (_activeSubtitleIndex != -1 || embedded != null) {
      _offSubtitleIndex = _activeSubtitleIndex == -1
          ? null
          : _activeSubtitleIndex;
      _offSubtitleTrack = _offSubtitleIndex == null ? embedded : null;
      _disableSubtitle();
      _subtitleNote('player.off'.tr());
      return;
    }
    final index = _offSubtitleIndex;
    if (index != null && index < _subtitles.length) {
      unawaited(_loadSubtitle(index));
      _subtitleNote(_subtitles[index].label);
      return;
    }
    final tracks = c?.subtitleTracks ?? const <PlayerSubtitleTrack>[];
    final track =
        tracks.where((t) => t.id == _offSubtitleTrack).firstOrNull ??
        (_subtitles.isEmpty ? tracks.firstOrNull : null);
    if (track != null) {
      unawaited(_selectEmbeddedSubtitle(track));
      _subtitleNote(track.label);
      return;
    }
    if (_subtitles.isEmpty) {
      _openSubtitleSheet();
      return;
    }
    final next = _externalSubtitleFor(_subtitles, null);
    unawaited(_loadSubtitle(next < 0 ? 0 : next));
    _subtitleNote(_subtitles[next < 0 ? 0 : next].label);
  }

  void _subtitleNote(String what) => _toast(
    '${'player.subtitles'.tr()}: $what',
    icon: Icons.closed_caption_rounded,
  );

  // ── carried to the next film ──────────────────────────────────────────────

  void _rememberDesktopQuality(int height) {
    if (!isDesktopPlatform || _hive.isIncognito) return;
    unawaited(
      _hive.savePreferredQuality(DesktopMemory.standingQuality(height)),
    );
  }

  void _rememberDesktopSubtitle(String choice) {
    if (!isDesktopPlatform || _hive.isIncognito) return;
    final key = choice == TitlePrefsStore.subtitleOff
        ? DesktopMemory.subtitlesOff
        : DesktopMemory.languageKey(
            choice.replaceFirst(TitlePrefsStore.embeddedSubtitle, ''),
          );
    if (key != null) unawaited(_hive.saveDesktopSubtitle(key));
  }

  /// The language last read on this computer, for a title that has no choice
  /// of its own. False when there is none and the usual order decides.
  bool _pickDesktopSubtitle(List<SubtitleEntity> subs) {
    if (!isDesktopPlatform) return false;
    final wanted = _hive.getDesktopTracks().subtitle;
    if (wanted == null) return false;
    if (wanted == DesktopMemory.subtitlesOff) {
      _pendingEmbeddedChoice = TitlePrefsStore.subtitleOff;
      return true;
    }
    final row = subs.indexWhere(
      (s) => SubtitleAutoTranslate.languageOf(s.label) == wanted,
    );
    if (row >= 0) {
      unawaited(_loadSubtitle(row, remember: false));
      return true;
    }
    final c = _controller;
    final inStream =
        c != null && c.supportsSubtitleTracks && c.value.isInitialized
        ? c.subtitleTracks
              .where((t) => SubtitleAutoTranslate.languageOf(t.label) == wanted)
              .firstOrNull
        : null;
    if (inStream == null) return false;
    unawaited(c!.setSubtitleTrack(inStream.id));
    return true;
  }

  void _rememberDesktopAudio(String id) {
    if (!isDesktopPlatform || _hive.isIncognito) return;
    final track = _controller?.audioTracks.where((t) => t.id == id).firstOrNull;
    final key = DesktopMemory.languageKey(track?.language, track?.title);
    if (key != null) unawaited(_hive.saveDesktopAudio(key));
  }

  /// Once per stream: the language last listened to on this computer.
  (String?, String?)? _desktopAudioChoice(PlayerController? c) {
    if (!isDesktopPlatform || c == null || identical(_audioAppliedFor, c)) {
      return null;
    }
    if (!c.supportsAudioTracks || c.audioTracks.isEmpty) return null;
    _audioAppliedFor = c;
    final lang = _hive.getDesktopTracks().audio;
    return lang == null ? null : (lang, null);
  }

  /// "Continuing from 42:10", with the way back to the beginning. On a computer
  /// for the place this page was opened at, and everywhere for an episode the
  /// player went on to by itself.
  void _noteResumed(Duration at) {
    if (_resumeNoted) return;
    _resumeNoted = true;
    if (_inParty || _isLive || !DesktopMemory.tellsResume(at)) return;
    _toast(
      'player.continuing_from'.tr(args: [_formatDuration(at)]),
      icon: Icons.history_rounded,
      duration: const Duration(seconds: 8),
      // A remote has no way up to it.
      action: isTvPlatform ? null : 'tonight.start_over'.tr(),
      onAction: () => _issueSeek(Duration.zero, source: _SeekSource.absolute),
    );
  }

  // ── right click ───────────────────────────────────────────────────────────

  Widget _buildContextMenu() => Positioned(
    left: 0,
    top: 0,
    child: DesktopPlayerMenu(
      key: _menuKey,
      entries: _contextMenu,
      onOpenChanged: (open) {
        _menuOpen = open;
        if (!open) _scheduleHide();
      },
    ),
  );

  List<List<DesktopMenuEntry>> _contextMenu() {
    final c = _controller;
    final playing = c?.value.isPlaying ?? false;
    final quality = _qualityMenu;
    return [
      [
        DesktopMenuEntry(
          label: playing ? 'player.pause'.tr() : 'player.play'.tr(),
          icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          hint: 'player.key_space'.tr(),
          onPick: _playbackReady ? _togglePlay : null,
        ),
        DesktopMenuEntry(
          label: _isFullscreen
              ? 'player.exit_fullscreen'.tr()
              : 'player.fullscreen'.tr(),
          icon: _isFullscreen
              ? Icons.fullscreen_exit_rounded
              : Icons.fullscreen_rounded,
          hint: 'F',
          onPick: _toggleFullscreen,
        ),
      ],
      [
        DesktopMenuEntry(
          label: 'player.speed'.tr(),
          icon: Icons.speed_rounded,
          value: _speedLabel(_playbackSpeed),
          submenu: _speedMenu,
        ),
        if (_subtitleMenu case final menu?)
          DesktopMenuEntry(
            label: 'player.subtitles'.tr(),
            icon: Icons.closed_caption_rounded,
            submenu: menu,
          )
        else
          DesktopMenuEntry(
            label: 'player.subtitles'.tr(),
            icon: Icons.closed_caption_rounded,
            hint: 'S',
            onPick: _openSubtitleSheet,
          ),
        if (_hasAudioTrackChoice)
          DesktopMenuEntry(
            label: 'player.audio_track'.tr(),
            icon: Icons.audiotrack_rounded,
            value: _activeAudioTrackLabel(),
            submenu: choiceMenu<PlayerAudioTrack>(
              values: c!.audioTracks,
              isCurrent: (t) => t.id == c.activeAudioTrackId,
              label: _audioTrackLabel,
              onPick: (t) => _switchAudioTrack(t.id),
            ),
          ),
        if (quality != null)
          DesktopMenuEntry(
            label: 'player.quality'.tr(),
            icon: Icons.high_quality_rounded,
            value: _qualityChipLabel,
            submenu: quality,
          ),
      ],
      [
        DesktopMenuEntry(
          label: 'player.mini_player'.tr(),
          icon: Icons.picture_in_picture_alt_rounded,
          hint: 'I',
          onPick: _openMiniPlayer,
        ),
        DesktopMenuEntry(
          label: 'player.always_on_top'.tr(),
          checked: DesktopWindow.pinned.value,
          onPick: () => DesktopWindow.setPinned(!DesktopWindow.pinned.value),
        ),
      ],
      [
        DesktopMenuEntry(
          label: 'player.shortcuts_title'.tr(),
          icon: Icons.keyboard_rounded,
          hint: '?',
          onPick: _openShortcutsSheet,
        ),
      ],
    ];
  }
}
