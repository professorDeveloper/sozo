// ignore_for_file: invalid_use_of_protected_member
part of 'player_page.dart';

extension _PlayerGestures on _PlayerPageState {
  /// Phones and tablets: taps are resolved here rather than by a double-tap
  /// recogniser, which held every single tap back by 300 ms.
  bool get _tapTap => !isDesktopPlatform && !_compact;

  /// Whether a touch on the picture belongs to the open panel rather than to
  /// playback.
  ///
  /// The detector these gestures hang off is an ancestor of the whole Stack
  /// (see player_page.dart), so it stays in the hit-test path under the quality
  /// and episode panel, whose surface takes no pointers of its own. Every
  /// gesture path therefore has to ask this one question, and ask it the same
  /// way: a tap closes the panel, a pull downwards closes it, and nothing else
  /// reaches the picture. Checked per gesture rather than by unregistering the
  /// recognisers, because the panel opens and closes without the detector being
  /// rebuilt.
  bool get _panelOwnsGesture => _panel != _SidePanel.none;

  void _onVideoTap(Offset at, BoxConstraints constraints) {
    // While a panel is up it owns the picture's gestures — see
    // [_panelOwnsGesture]. A tap means "put the panel away"; it used to toggle
    // the controls behind it, so the panel stayed open and the tap read as
    // ignored. The pending tap goes with it, or half a double tap made before
    // the panel opened would resolve into a seek under it.
    if (_panelOwnsGesture) {
      _tapTimer?.cancel();
      _tapSeek.reset();
      _closePanel();
      if (isMobilePlatform) HapticFeedback.selectionClick();
      return;
    }
    final c = _controller;
    final ready =
        c != null &&
        c.value.isInitialized &&
        !_initializing &&
        _errorMessage == null;
    final action = _tapSeek.onTap(
      TapSeekTracker.zoneOf(at.dx, constraints.maxWidth),
      _now,
      // No panel is checked here: the gate above returned already, and two
      // places deciding what an open panel does to a tap is how they came
      // apart in the first place.
      canSeek: ready && !_isLive,
      centreTogglesPlay: ready,
    );
    _tapTimer?.cancel();
    if (action == TapAction.pending) {
      _tapTimer = Timer(_tapSeek.doubleTapWindow, () {
        if (!mounted) return;
        final late = _tapSeek.flush(_now);
        if (late != null) _runTapAction(late);
      });
      return;
    }
    _runTapAction(action);
  }

  void _runTapAction(TapAction action) {
    switch (action) {
      case TapAction.pending:
        return;
      case TapAction.toggleControls:
        _toggleControls();
      case TapAction.togglePlay:
        _togglePlay();
      case TapAction.seekBack:
      case TapAction.seekForward:
        final dir = action == TapAction.seekBack ? -1 : 1;
        _seekRelative(_seekStep * dir);
        _showSeekRipple(dir);
    }
    // One tick per action, here and nowhere else: the cases used to fire their
    // own as well, so a seek and a play toggle buzzed twice.
    //
    // The ripple is on the far side of the thumb; the tick is what says the
    // tap landed while the eyes stay on the picture.
    if (isMobilePlatform) HapticFeedback.selectionClick();
  }

  /// [initialDeltaPx]: how far the finger has already travelled from where
  /// it touched down, by the time the swipe was recognised as horizontal.
  void _onHDragStart(
    DragStartDetails _, {
    double initialDeltaPx = 0,
    required double widthPx,
  }) {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    _hideTimer?.cancel();
    if (!_controlsVisible) {
      // setState, not a bare assignment. The overlay is painted by a
      // FadeTransition, which rebuilds only itself, while `_controlsVisible` is
      // also read by the `IgnorePointer` inside _buildControlsOverlay. Flipping
      // the flag without a rebuild faded the controls in over the video and
      // left every one of them inert: play/pause, the seek bar, every button.
      // Measured — a swipe then a tap on the play button gave opacity=1.0 with
      // zero taps delivered. And since _scheduleHide only fires while the video
      // is PLAYING, pausing in that state left the dead overlay up for good.
      setState(() => _controlsVisible = true);
      _controlsAnimation.forward();
    }
    FramePreviewService.scrubbing = true;
    _scrub.value = _ScrubState(
      baseline: c.value.position,
      duration: c.value.duration,
      deltaPx: initialDeltaPx,
      widthPx: widthPx,
    );
  }

  void _onHDragUpdate(DragUpdateDetails details, BoxConstraints constraints) {
    final state = _scrub.value;
    if (state == null) return;
    final next = state.copyWith(deltaPx: state.deltaPx + details.delta.dx);
    // A tick when the finger crosses back into "never mind", and out of it.
    if (next.cancels != state.cancels) HapticFeedback.selectionClick();
    _scrub.value = next;
  }

  void _onHDragEnd(DragEndDetails _) {
    unawaited(FramePreviewService.endScrub());
    final state = _scrub.value;
    final c = _controller;
    FramePreviewService.scrubbing = false;
    _scrub.value = null;
    if (state == null || c == null || !c.value.isInitialized) {
      _scheduleHide();
      return;
    }
    // Brought back to where it began: nothing to do. It used to seek to the
    // position the swipe started from, a jump backwards and a rebuffer.
    if (state.cancels) {
      _scheduleHide();
      return;
    }
    // Route through the one gate so the swipe-scrub honours the party control
    // rule and broadcasts the seek, like every other seek surface — and so the
    // bar pins its thumb to the target while the seek is outstanding, which
    // this surface and the double tap were the two that never did.
    _issueSeek(state.previewPosition(), source: _SeekSource.absolute);
    _scheduleHide();
  }

  void _onHDragCancel() {
    unawaited(FramePreviewService.endScrub());
    FramePreviewService.scrubbing = false;
    _scrub.value = null;
    _scheduleHide();
  }

  void _onLongPressStart(LongPressStartDetails _) {
    if (_controlsVisible) return;
    final c = _controller;
    if (c == null || !c.value.isInitialized || !c.value.isPlaying) return;
    // A guest without control must not boost; and when we do boost, share the
    // rate so peers speed up together instead of the host's heartbeat leaking a
    // 2x-advanced position that jerks guests forward.
    if (_partyBlockLocal()) return;
    _speedBeforeBoost = _playbackSpeed;
    _speedBoost.value = true;
    c.setPlaybackSpeed(_longPressBoost);
    _partyEmit('rate', rate: _longPressBoost);
  }

  void _onLongPressEnd(LongPressEndDetails _) => _releaseSpeedBoost();

  /// Puts the rate back where the hold found it.
  ///
  /// Kept apart from [_onLongPressEnd] because the hold also ends without one:
  /// the notification shade comes down over the held finger and Flutter sends
  /// only a PointerCancel (LongPressGestureRecognizer stops calling
  /// onLongPressCancel once it has won the arena), and backgrounding the app
  /// ends the touch with no gesture callback at all. Left unreleased the audio
  /// stayed at 2x with the badge on screen while `_playbackSpeed` still read
  /// 1x — so the speed sheet showed 1x as the current one and picking it
  /// changed nothing.
  void _releaseSpeedBoost() {
    if (!_speedBoost.value) return;
    _speedBoost.value = false;
    final c = _controller;
    final restore = _speedBeforeBoost ?? 1.0;
    _speedBeforeBoost = null;
    if (c != null && c.value.isInitialized) {
      c.setPlaybackSpeed(restore);
    }
    _partyEmit('rate', rate: restore);
  }

  void _showSeekRipple(int direction) {
    final burst = _seekRipple.value;
    _seekRipple.value = (
      dir: direction,
      secs: burst.dir == direction ? burst.secs + _seekSeconds : _seekSeconds,
    );
    _seekRippleController.forward(from: 0);
    _seekRippleTimer?.cancel();
    _seekRippleTimer = Timer(_tapSeek.rippleWindow, () {
      if (!mounted) return;
      _seekRipple.value = (dir: 0, secs: 0);
    });
  }

  // ── scale: the one recogniser that covers both hands ──────────────────────
  //
  // Flutter refuses a pan recogniser and a scale recogniser on the same
  // detector — scale is a superset of pan, and having both asserts. So the
  // player now registers only onScale*, and one finger is routed straight back
  // into the pan logic below, unchanged. ScaleUpdateDetails carries everything
  // DragUpdateDetails did: focalPointDelta is delta, localFocalPoint is
  // localPosition.
  //
  // pointerCount is checked on every update rather than once at the start,
  // because a second finger often lands a frame or two after the first.

  void _onScaleStart(ScaleStartDetails d, BoxConstraints constraints) {
    _zoomAtPinchStart = _videoZoom.value;
    _onPanStart(
      DragStartDetails(
        globalPosition: d.focalPoint,
        localPosition: d.localFocalPoint,
      ),
      constraints,
    );
  }

  void _onScaleUpdate(ScaleUpdateDetails d, BoxConstraints constraints) {
    if (d.pointerCount < 2 && _pinchLatched) return;
    if (d.pointerCount >= 2) {
      // Cropping the picture behind an open panel is the same mistake as
      // sliding the brightness behind it: the panel owns the touch.
      if (_panelOwnsGesture) return;
      // A pinch cancels whatever the single-finger path had begun, so a
      // brightness slide does not keep running under the zoom.
      if (_dragStart != null) _onPanCancel();
      final next = (_zoomAtPinchStart * d.scale)
          .clamp(_kMinZoom, _kMaxZoom)
          .toDouble();
      if (next != _videoZoom.value) {
        _videoZoom.value = next;
        _swipeIndicator.value = _SwipeIndicator(_SwipeType.zoom, next);
      }
      return;
    }
    _onPanUpdate(
      DragUpdateDetails(
        globalPosition: d.focalPoint,
        localPosition: d.localFocalPoint,
        delta: d.focalPointDelta,
      ),
      constraints,
    );
  }

  void _onScaleEnd(ScaleEndDetails d) {
    // Taken away by the system rather than lifted: undo, never commit.
    if (_pointerCancelled) {
      _pointerCancelled = false;
      _pinchLatched = false;
      _onPanCancel();
      return;
    }
    if (d.pointerCount >= 1 || _dragStart == null) {
      // Fingers lifting out of a pinch, or a pinch that never became a drag.
      // A scrub or a brightness slide under way when the second finger came
      // down is cancelled: left alone, its card stayed on screen for good.
      if (_dragIsHorizontal == true) _onHDragCancel();
      if (_dragSwipeType != null) _swipeIndicator.value = null;
      _hideZoomBadgeSoon();
      _pinchLatched = d.pointerCount >= 1;
      _dragStart = null;
      _dragIsHorizontal = null;
      _dragSwipeType = null;
      return;
    }
    _pinchLatched = false;
    _onPanEnd(DragEndDetails(velocity: d.velocity));
  }

  /// Clears the zoom badge a moment after the fingers leave, the same way the
  /// brightness and volume badges clear.
  void _hideZoomBadgeSoon() {
    if (_swipeIndicator.value?.type != _SwipeType.zoom) return;
    Future.delayed(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      if (_swipeIndicator.value?.type == _SwipeType.zoom) {
        _swipeIndicator.value = null;
      }
    });
  }

  /// Back to untouched. Called when a new episode loads, since a crop tuned for
  /// one aspect ratio is wrong for the next.
  void _resetZoom() {
    if (_videoZoom.value == _kMinZoom) return;
    _videoZoom.value = _kMinZoom;
  }

  void _onPanStart(DragStartDetails d, BoxConstraints constraints) {
    // A swipe from the system's own gesture edges (back, home, the shade)
    // belongs to the system, not to brightness, volume or the scrub.
    final from = _pointerDownAt ?? d.localPosition;
    if (startsInSystemGestureArea(
      from,
      constraints.biggest,
      MediaQuery.of(context).systemGestureInsets,
    )) {
      _dragStart = null;
      _dragIsHorizontal = null;
      _dragSwipeType = null;
      return;
    }
    _dragStart = d.localPosition;
    _dragIsHorizontal = null;
    _dragSwipeType = null;
  }

  void _onPanUpdate(DragUpdateDetails d, BoxConstraints constraints) {
    final start = _dragStart;
    if (start == null) return;

    if (_panelOwnsGesture) {
      // Neither the sheet's grab handle nor the drawer's edge has a recogniser
      // of its own, so a pull on either fell through to this detector and slid
      // the screen brightness while the panel stayed exactly where it was.
      //
      // A pull dismisses, in the direction the panel came from: downwards for
      // the portrait sheet, and towards the edge the landscape drawer is
      // anchored to — which in Arabic or Sorani is the other one, because the
      // drawer is placed directionally (see player_page.panels.dart).
      // Every other direction does nothing rather than moving brightness,
      // volume or the position behind an open panel.
      final dy = d.localPosition.dy - start.dy;
      final toEnd = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
      final dx = (d.localPosition.dx - start.dx) * toEnd;
      final away = _isPortrait ? dy : dx;
      final across = _isPortrait ? dx.abs() : dy.abs();
      if (away > _kPanelDismissDragPx && away > across) {
        // Cleared first: _closePanel rebuilds, and this drag must not be read
        // again as a second dismissal once the panel is gone.
        _dragStart = null;
        _closePanel();
      }
      return;
    }

    if (_dragIsHorizontal == null) {
      final dx = (d.localPosition.dx - start.dx).abs();
      final dy = (d.localPosition.dy - start.dy).abs();
      if (dx < 8 && dy < 8) return;
      _dragIsHorizontal = dx > dy;

      if (_dragIsHorizontal!) {
        // Nothing to scrub on a broadcast, and a guest without control may not
        // seek. Refused here, at the start, not after a whole drag with a
        // preview drawn. An open panel is already handled above.
        if (_isLive || _partyBlockLocal()) {
          return;
        }
        final from = _pointerDownAt ?? start;
        _onHDragStart(
          DragStartDetails(
            globalPosition: d.globalPosition,
            localPosition: d.localPosition,
          ),
          initialDeltaPx: d.localPosition.dx - from.dx,
          // The long side, so the rate is the same held either way.
          widthPx: constraints.biggest.longestSide,
        );
        return;
      } else {
        final isLeft = start.dx < constraints.maxWidth * 0.5;
        _dragSwipeType = isLeft ? _SwipeType.brightness : _SwipeType.volume;
        if (!isDesktopPlatform) unawaited(_rebaseSwipeLevel(_dragSwipeType!));
      }
    }

    if (_dragIsHorizontal!) {
      _onHDragUpdate(d, constraints);
    } else if (!isDesktopPlatform) {
      // A disabled side is inert rather than reassigned: silently turning a
      // left-edge swipe into a volume change would be more surprising than
      // nothing happening, which is what the user asked for.
      final enabled = _dragSwipeType == _SwipeType.brightness
          ? _brightnessGestureEnabled
          : _volumeGestureEnabled;
      if (!enabled) return;
      final delta = -(d.delta.dy) / (constraints.maxHeight * 0.7);
      if (_dragSwipeType == _SwipeType.brightness) {
        _brightness = (_brightness + delta).clamp(0.0, 1.0).toDouble();
        if (_swipeLevelReady) _pushSystemLevels(brightness: true);
        _swipeIndicator.value = _SwipeIndicator(
          _SwipeType.brightness,
          _brightness,
        );
      } else {
        _volume = (_volume + delta).clamp(0.0, 1.0).toDouble();
        if (_swipeLevelReady) _pushSystemLevels(volume: true);
        _swipeIndicator.value = _SwipeIndicator(_SwipeType.volume, _volume);
      }
    }
  }

  /// The level a swipe starts from, read fresh: the volume keys and
  /// auto-brightness move them while the player is open. Movement made while
  /// the read is in flight is kept and added on top.
  Future<void> _rebaseSwipeLevel(_SwipeType type) async {
    final token = ++_swipeToken;
    final brightness = type == _SwipeType.brightness;
    final startLevel = brightness ? _brightness : _volume;
    _swipeLevelReady = false;
    double? fresh;
    try {
      fresh = await _systemControlsChannel.invokeMethod<double>(
        brightness ? 'getBrightness' : 'getVolume',
      );
    } catch (_) {}
    if (!mounted || token != _swipeToken) return;
    _swipeLevelReady = true;
    final moved = (brightness ? _brightness : _volume) - startLevel;
    if (fresh != null) {
      final level = (fresh + moved).clamp(0.0, 1.0).toDouble();
      if (brightness) {
        _brightness = level;
      } else {
        _volume = level;
        // The hardware keys move the system level without telling us, so the
        // remainder the player is holding was computed against a step that is
        // no longer the one it is on — it would make this swipe start quieter
        // than the overlay shows. The first push of the swipe puts a fresh one
        // back.
        _setPlayerGain(1.0);
      }
      if (_dragSwipeType == type) {
        _swipeIndicator.value = _SwipeIndicator(type, level);
      }
    }
    if (moved != 0) {
      _pushSystemLevels(brightness: brightness, volume: !brightness);
    }
  }

  void _onPanEnd(DragEndDetails d) {
    if (_dragIsHorizontal == true) {
      _onHDragEnd(d);
    } else if (_dragSwipeType != null) {
      final type = _dragSwipeType;
      Future.delayed(const Duration(milliseconds: 600), () {
        // Popping the player within this window disposes _swipeIndicator.
        if (!mounted) return;
        if (_swipeIndicator.value?.type == type) {
          _swipeIndicator.value = null;
        }
      });
    }
    _dragStart = null;
    _dragIsHorizontal = null;
    _dragSwipeType = null;
  }

  void _onPanCancel() {
    if (_dragIsHorizontal == true) _onHDragCancel();
    _swipeIndicator.value = null;
    _dragStart = null;
    _dragIsHorizontal = null;
    _dragSwipeType = null;
  }
}

/// How far down a panel has to be pulled before it closes. Well past the 8dp
/// the brightness and volume slides start at, so a finger that merely trembles
/// on the grab handle does not dismiss what the viewer is reading.
const double _kPanelDismissDragPx = 64;

/// Whether [at] lies in the strips the system keeps for its own gestures.
bool startsInSystemGestureArea(Offset at, Size size, EdgeInsets insets) =>
    at.dx < insets.left ||
    at.dx > size.width - insets.right ||
    at.dy < insets.top ||
    at.dy > size.height - insets.bottom;
