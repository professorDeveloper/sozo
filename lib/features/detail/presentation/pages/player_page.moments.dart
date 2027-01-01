part of 'player_page.dart';

/// Keeping the scene on screen to come back to. See [Moment].
extension _PlayerMoments on _PlayerPageState {
  bool get _canSaveMoment =>
      !_isLive &&
      !_partyElsewhere &&
      (widget.args.contentUrl?.isNotEmpty ?? false);

  Future<void> _saveMoment() async {
    final controller = _controller;
    final url = widget.args.contentUrl;
    if (!_canSaveMoment || controller == null || url == null) return;
    final at = _placeNow;
    if (at <= Duration.zero) return;
    final ep =
        widget.args.isSerial &&
            _episodeIndex >= 0 &&
            _episodeIndex < _episodes.length
        ? _episodes[_episodeIndex]
        : null;
    final now = DateTime.now();
    final moment = Moment(
      id: '${now.microsecondsSinceEpoch}',
      contentUrl: url,
      provider: widget.args.provider,
      title: widget.args.title,
      thumbnail: widget.args.thumbnail,
      episode: ep?.episode ?? widget.args.offlineEpisodeNumber,
      place: _placeOf(ep),
      positionMs: at.inMilliseconds,
      durationMs: controller.value.duration.inMilliseconds,
      savedAt: now.millisecondsSinceEpoch,
    );
    final moments = getIt<MomentsService>();
    // Asked for at once: the film goes on while the rest is written.
    final picture = _momentPicture(controller, at);
    await moments.save(moment);
    unawaited(HapticFeedback.lightImpact());
    _toast(
      'moments.saved'.tr(args: [momentTime(at)]),
      icon: Icons.bookmark_added_rounded,
      duration: const Duration(seconds: 4),
      action: 'tracker.undo'.tr(),
      onAction: () => unawaited(moments.remove(moment.id)),
    );
    final bytes = await picture;
    if (bytes != null && bytes.isNotEmpty) {
      await moments.keepPicture(moment.id, bytes);
    }
  }

  /// The frame on screen where the engine gives one, else the one the seek bar
  /// would show for that place.
  Future<Uint8List?> _momentPicture(
    PlayerController controller,
    Duration at,
  ) async {
    final url = _videoUrl;
    final canDecode = _canGeneratePreview;
    try {
      final onScreen = await controller.grabFrame();
      if (onScreen != null && onScreen.isNotEmpty) return onScreen;
      if (!canDecode || url == null) return null;
      return await FramePreviewService.previewFrame(
        url,
        _headers,
        at.inMilliseconds,
        hls: _isHls,
      );
    } catch (e) {
      _plog('no picture for the moment: $e', level: LogLevel.warn);
      return null;
    }
  }
}
