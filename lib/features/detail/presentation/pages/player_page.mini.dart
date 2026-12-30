// ignore_for_file: invalid_use_of_protected_member
part of 'player_page.dart';

/// The corner player on a phone (see [PlayerDock]): the button that puts it
/// there, what it draws, and the screen it hands back to the app.
extension _PlayerMini on _PlayerPageState {
  /// A tap target Apple and Material both accept, round a smaller disc.
  static const double _target = 44;

  /// The button beside Back. The desktop has its own.
  ///
  /// There is no swipe down for it: a vertical drag anywhere on the picture
  /// is brightness or volume.
  bool get _canMinimise => !isDesktopPlatform && _canDock;

  /// The app gets its orientation, bars and brightness back while the video
  /// plays on in the corner.
  void _leaveScreen() {
    _dockedVertical = _pictureVertical;
    _handBackBrightness();
    _syncAutoPip();
    unawaited(_restoreAppScreen());
  }

  bool? get _pictureVertical {
    final size = _controller?.value.size ?? Size.zero;
    return size.isEmpty ? null : size.width < size.height;
  }

  /// The full player's own screen again, held the way it was.
  void _takeScreenBack() {
    final vertical = _pictureVertical;
    // Another shape opened in the corner, where it could not turn the phone.
    if (vertical != null && vertical != _dockedVertical) {
      if (vertical && !_isPortrait) {
        _isPortrait = _autoPortrait = true;
      } else if (!vertical && _isPortrait && _autoPortrait) {
        _isPortrait = _autoPortrait = false;
      }
    }
    _reapplyBrightness();
    _syncAutoPip();
    unawaited(_enterFullscreen());
  }

  /// A Short or a quiz clip started to play. A guest who may not pause the
  /// party closes the corner player instead: the room would start it again.
  void _yieldSound() {
    if (!mounted) return;
    if (_docked && _inParty && !_canPartyControl) {
      _closeDock();
      return;
    }
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      _autoplayOverride = false;
    } else if (c.value.isPlaying) {
      _togglePlay();
    }
  }

  /// Where a dialog of this page belongs: the corner box has no room for one.
  BuildContext get _dialogContext => !_phoneDocked
      ? context
      : GoRouter.of(context).routerDelegate.navigatorKey.currentContext ??
            context;

  /// The picture itself opens the full player and moves the box; play or
  /// pause, and close, sit in its top corners, clear of the subtitles.
  Widget _buildPhoneDock() {
    final c = _controller;
    final dock = PlayerDock.instance;
    final ready =
        c != null &&
        c.value.isInitialized &&
        !_initializing &&
        _errorMessage == null &&
        _pluginRequired == null;
    return Positioned.fill(
      child: MediaQuery.withClampedTextScaling(
        minScaleFactor: 1,
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          button: true,
          label: '${widget.args.title}. ${'player.mini_open'.tr()}',
          onTap: _expandFromDock,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: _expandFromDock,
            onPanStart: (_) => dock.dragStart(),
            onPanUpdate: (d) => dock.dragBy(d.delta),
            onPanEnd: (d) => dock.dragEnd(d.velocity.pixelsPerSecond),
            onPanCancel: () {
              if (dock.dragging) dock.dragEnd(Offset.zero);
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (ready)
                  PositionedDirectional(
                    top: 0,
                    start: 0,
                    child: ListenableBuilder(
                      listenable: c,
                      builder: (_, _) {
                        final playing = c.value.isPlaying;
                        return _dockButton(
                          icon: playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          label: (playing ? 'player.pause' : 'player.play')
                              .tr(),
                          busy: playing && c.value.isBuffering,
                          onTap: _inParty && !_canPartyControl
                              ? null
                              : _togglePlay,
                        );
                      },
                    ),
                  ),
                PositionedDirectional(
                  top: 0,
                  end: 0,
                  child: _dockButton(
                    icon: Icons.close_rounded,
                    label: 'general.close'.tr(),
                    onTap: _closeDock,
                  ),
                ),
                if (ready && !_isLive)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: ExcludeSemantics(child: _dockProgress(c)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dockButton({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool busy = false,
  }) {
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      label: label,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        // Dimmed, it still takes the tap: it was not aimed at the picture.
        onTap: onTap ?? () {},
        child: SizedBox.square(
          dimension: _target,
          child: Center(
            child: Container(
              width: 30,
              height: 30,
              decoration: const BoxDecoration(
                color: Color(0x80000000),
                shape: BoxShape.circle,
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (busy)
                    const CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  Icon(
                    icon,
                    size: 19,
                    color: Colors.white.withValues(
                      alpha: onTap == null ? 0.38 : 1,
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

  Widget _dockProgress(PlayerController c) => RepaintBoundary(
    child: ListenableBuilder(
      listenable: c,
      builder: (_, _) {
        final total = c.value.duration.inMilliseconds;
        return LinearProgressIndicator(
          value: total > 0
              ? (c.value.position.inMilliseconds / total).clamp(0.0, 1.0)
              : 0,
          minHeight: 3,
          backgroundColor: Colors.white24,
          valueColor: AlwaysStoppedAnimation(AppColors.primary),
        );
      },
    ),
  );

  /// Loading, or what went wrong. Trying again and the other sources are in
  /// the full player, a tap away.
  Widget _buildPhoneDockStatus() {
    final message =
        _errorMessage ??
        (_pluginRequired != null
            ? (kStoreEdition
                      ? 'edition.not_here'
                      : 'watch_party.plugin_required_title')
                  .tr()
            : null);
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: message == null
            ? const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2.4,
                ),
              )
            : Padding(
                padding: const EdgeInsets.fromLTRB(12, _target, 12, 8),
                child: MediaQuery.withNoTextScaling(
                  child: Text(
                    message,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
      ),
    );
  }
}
