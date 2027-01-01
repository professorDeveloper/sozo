// ignore_for_file: invalid_use_of_protected_member
part of 'player_page.dart';

/// Handing the episode to a television.
///
/// The hand-off carries three things the receiver cannot obtain for itself: the
/// headers the CDN requires, the subtitle track the viewer is actually reading,
/// and the position they are at. Missing any one of them turns casting into a
/// worse way to watch — a 403, the wrong language, or starting over.
///
/// The phone stops playing but stays in the player. It is now the remote: the
/// same transport controls, wired to the session instead of the local surface.
/// Leaving the page would strand a viewer whose only pause button had just gone
/// with it.
extension _PlayerCast on _PlayerPageState {
  /// One place decides what can be cast, and it is [castTypeFor].
  ///
  /// A downloaded episode is deliberately among the things it refuses: the
  /// package can serve a local file to a receiver, but it is the case least
  /// likely to be worth the battery and the wait, and a slow offer is worse
  /// than none.
  bool get _canCast {
    final url = _publicUrl;
    if (url == null || url.isEmpty) return false;
    return castTypeFor(url, hint: _mediaType) != null;
  }

  CastMedia? _buildCastMedia() {
    final url = _publicUrl;
    if (url == null) return null;
    final type = castTypeFor(url, hint: _mediaType);
    if (type == null) return null;

    // Only the track being read. A receiver handed the whole list shows a
    // picker on the television, which is a remote control the viewer does not
    // have in their hand. The one ON SCREEN, not the provider's default: those
    // differ whenever the viewer picked another language — or turned subtitles
    // off, which the television used to switch straight back on.
    final idx = _activeSubtitleIndex;
    final active = idx >= 0 && idx < _subtitles.length
        ? [_subtitles[idx]]
        : const <SubtitleEntity>[];
    final subtitles = [
      for (final s in active)
        if (CastHandoff.isSendable(s.file) && s.cipher == null)
          CastSubtitle(
            url: s.file,
            label: s.label,
            language: s.label,
            format: CastHandoff.subtitleFormatFor(s.file),
          ),
    ];

    return CastMedia(
      url: url,
      type: type,
      httpHeaders: _headers,
      title: widget.args.title,
      imageUrl: widget.args.thumbnail,
      // Where they are, not where the episode starts. Casting mid-episode is
      // the common case — the phone was the wrong screen all along.
      startPosition: CastHandoff.startPositionFor(
        isLive: _isLive,
        position: _retryPosition,
      ),
      subtitles: subtitles,
      defaultSubtitle: subtitles.isEmpty ? null : subtitles.first,
    );
  }

  Future<void> _openCastSheet() async {
    final media = _buildCastMedia();
    if (media == null) {
      _toast('player.cast_unsupported'.tr());
      return;
    }

    final cast = _cast;
    cast.startDiscovery();

    Widget sheet(BuildContext sheetContext) => AnimatedBuilder(
      animation: cast,
      builder: (context, _) => _CastSheet(
        cast: cast,
        onPick: (device) async {
          Navigator.of(sheetContext).pop();
          await _castTo(device, media);
        },
      ),
    );
    await (_iosSheets
        ? _showSheet<void>(builder: sheet)
        : showModalBottomSheet<void>(
            context: context,
            backgroundColor: AppColors.background,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
            ),
            builder: sheet,
          ));
    cast.stopDiscovery();
  }

  Future<void> _castTo(CastDevice device, CastMedia media) async {
    // Paused before the hand-off, not after. Two copies of the same episode
    // playing a second apart in the same room is the thing people notice, and
    // they notice it as the app being broken.
    await _controller?.pause();
    final ok = await _cast.castTo(device, media);
    if (!mounted) return;
    if (!ok) {
      await _controller?.play();
      _toast('player.cast_failed'.tr(args: [device.name]));
      return;
    }
    _followCast();
    setState(() {});
  }

  /// The television is the one playing now, so the place is the one it reports.
  void _followCast() {
    _awayUrl = _publicUrl;
    unawaited(_castPlace?.cancel());
    var saved = _now;
    _castPlace = _cast.positionStream?.listen((at) {
      // A receiver that is done says 0:00.
      if (_isLive || at <= Duration.zero || _awayUrl != _publicUrl) return;
      _noteMoved(at);
      _awayAt = at;
      if (_now - saved < const Duration(seconds: 5)) return;
      saved = _now;
      _saveHistory(notify: false);
    });
    _cast
      ..removeListener(_castChange)
      ..addListener(_castChange);
  }

  /// The television ended it: switched off, or taken by another app. The phone
  /// stays paused, at the place the room got to.
  void _onCastChange() {
    if (_cast.isCasting || _castPlace == null || !mounted) return;
    _unfollowCast();
    unawaited(_bringBackFromCast());
  }

  Future<void> _bringBackFromCast() async {
    final c = _controller;
    final at = _awayAt;
    if (c == null || !c.value.isInitialized || at == null) return;
    await _bringBack(
      c,
      CastHandoff.returnPositionFor(at: at, of: c.value.duration),
    );
  }

  void _unfollowCast() {
    _cast.removeListener(_castChange);
    unawaited(_castPlace?.cancel());
    _castPlace = null;
  }

  Future<void> _stopCasting() async {
    // Where the television got to, asked BEFORE the session goes — once it is
    // stopped there is nobody left to ask. The phone's own controller has sat
    // paused at the hand-off point all along, so resuming it as it was replayed
    // everything the room had just watched on the television.
    Duration? reached;
    if (!_isLive) {
      try {
        reached = await _cast.positionStream?.first.timeout(
          const Duration(seconds: 2),
        );
      } catch (_) {}
    }
    _unfollowCast();
    await _cast.stopCasting();
    if (!mounted) return;
    setState(() {});
    if (reached != null && reached > Duration.zero && _awayUrl == _publicUrl) {
      _awayAt = reached;
    }
    await _bringBackFromCast();
    await _controller?.play();
  }

  /// Renders nothing unless a session is live, so the stack can hold it
  /// unconditionally.
  Widget _buildCastOverlay() {
    return AnimatedBuilder(
      animation: _cast,
      builder: (context, _) => _cast.isCasting
          ? Positioned.fill(
              child: _CastOverlay(
                cast: _cast,
                title: widget.args.title,
                onStop: _stopCasting,
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

class _CastSheet extends StatelessWidget {
  const _CastSheet({required this.cast, required this.onPick});

  final CastController cast;
  final ValueChanged<CastDevice> onPick;

  @override
  Widget build(BuildContext context) {
    final devices = cast.devices;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'player.cast_to'.tr(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                if (cast.scanning)
                  const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (devices.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  cast.scanning
                      ? 'player.cast_searching'.tr()
                      : 'player.cast_none'.tr(),
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              )
            else
              for (final d in devices)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.tv_rounded, color: Colors.white70),
                  title: Text(
                    d.name,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  subtitle: Text(
                    d.address.address,
                    style: const TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                  onTap: () => onPick(d),
                ),
          ],
        ),
      ),
    );
  }
}

/// What the phone shows while the television is the screen.
///
/// A full cover rather than a badge. The local surface is paused on a frame
/// that no longer matches what is on the TV, and leaving it visible under a
/// small indicator reads as two players disagreeing — the exact confusion the
/// hand-off is supposed to remove.
class _CastOverlay extends StatelessWidget {
  const _CastOverlay({
    required this.cast,
    required this.title,
    required this.onStop,
  });

  final CastController cast;
  final String title;
  final Future<void> Function() onStop;

  @override
  Widget build(BuildContext context) {
    final playing = cast.state == SessionState.playing;
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cast_connected_rounded,
                size: 44,
                color: Colors.white70,
              ),
              const SizedBox(height: 14),
              Text(
                'player.cast_active'.tr(args: [cast.device?.name ?? 'TV']),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const SizedBox(height: 22),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _CastButton(
                    icon: Icons.replay_10_rounded,
                    onTap: () => _nudge(cast, const Duration(seconds: -10)),
                  ),
                  const SizedBox(width: 18),
                  _CastButton(
                    icon: playing
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    big: true,
                    onTap: () => playing ? cast.pause() : cast.play(),
                  ),
                  const SizedBox(width: 18),
                  _CastButton(
                    icon: Icons.forward_30_rounded,
                    onTap: () => _nudge(cast, const Duration(seconds: 30)),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              TextButton.icon(
                onPressed: onStop,
                icon: const Icon(Icons.stop_rounded, size: 18),
                label: Text('player.cast_stop'.tr()),
                style: TextButton.styleFrom(foregroundColor: Colors.white70),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Relative seeking, from the position the receiver reports.
  ///
  /// The phone's own controller was paused at the hand-off and has been wrong
  /// ever since, so seeking from it would jump the television back to wherever
  /// the phone stopped.
  static Future<void> _nudge(CastController cast, Duration by) async {
    final at = await cast.positionStream?.first;
    if (at == null) return;
    final target = at + by;
    await cast.seek(target < Duration.zero ? Duration.zero : target);
  }
}

class _CastButton extends StatelessWidget {
  const _CastButton({
    required this.icon,
    required this.onTap,
    this.big = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool big;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    icon: Icon(icon, size: big ? 40 : 28),
    color: Colors.white,
  );
}
