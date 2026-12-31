import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/player/media_controller.dart';
import 'package:soplay/core/player/player_dock.dart';
import 'package:soplay/core/player/solo_sound.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/system/reduce_motion.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/trailer/trailer_query.dart';
import 'package:soplay/core/trailer/trailer_service.dart';
import 'package:soplay/core/ui/desktop_input.dart';

/// The title's trailer, playing in the header behind everything else.
///
/// ## What it does and when
///
/// The poster is what the page opens with and stays the whole time — this
/// draws over it, and only once there is something worth drawing. The order is
/// deliberate:
///
///  1. The page arrives and the poster is already correct.
///  2. The hero flight, if there was one, finishes.
///  3. A quiet delay, so somebody who opened this page to read the synopsis and
///     leave never sees a video start at all.
///  4. The trailer resolves and buffers, still invisible.
///  5. It cross-fades in, muted.
///
/// Nothing before step 5 changes a pixel. A preview that appears while the
/// poster is still travelling is the same defect as gradients arriving early —
/// motion competing with motion — and one that appears the instant the page
/// opens turns every tap into an unasked-for video.
///
/// ## Why muted, and why it stays that way unless asked
///
/// Sound that starts by itself is hostile on a phone: in a room with other
/// people, on a commute, at night. It starts muted and the speaker button is
/// the only way to change that. The choice is not remembered between titles
/// either — unmuting one trailer is not a standing instruction to play sound
/// on the next page somebody opens.
///
/// ## What stops it
///
/// Scrolling past the header, leaving the page, the app going to the
/// background, a phone's corner player playing something already (even muted,
/// the trailer would take Android's audio focus from it), and the setting
/// being turned off while it plays. A trailer that
/// keeps decoding under a page nobody is looking at is a battery drain the
/// viewer cannot see the cause of. It never starts on a device asked for less
/// motion or for no videos that play by themselves.
class HeroTrailerPreview extends StatefulWidget {
  const HeroTrailerPreview({
    super.key,
    required this.query,
    required this.active,
    this.over,
  });

  /// What to play, handed to the service rather than resolved here: the
  /// trailer button on the same page asks with the same value, and the service
  /// answers the second one from the first one's lookup.
  final TrailerQuery query;

  /// Whether the header is on screen. Driven by the page's scroll position, so
  /// the preview stops when it is scrolled away and resumes when it is not.
  final bool active;

  /// What stands over the video: the header's scrims and title. Handed the
  /// mute button while a trailer plays, because under them it could be
  /// neither seen nor pressed.
  final Widget Function(BuildContext context, Widget? mute)? over;

  /// How long the page is left alone before anything is fetched.
  ///
  /// Long enough that opening a title, glancing at it and going back never
  /// costs a video request; short enough that somebody who stays gets the
  /// preview while still looking at the header.
  static const Duration startDelay = Duration(milliseconds: 2200);

  @override
  State<HeroTrailerPreview> createState() => _HeroTrailerPreviewState();
}

class _HeroTrailerPreviewState extends State<HeroTrailerPreview>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  PlayerController? _controller;
  late final AnimationController _fade;

  /// Scrolled away: fading out, and released when it is gone.
  bool _leaving = false;
  Timer? _startTimer;
  bool _muted = true;
  bool _routeActive = false;
  bool _foreground = true;
  bool _still = false;
  bool _starting = false;

  bool get _canPlay => widget.active && _allowed;

  bool get _allowed =>
      mounted &&
      _routeActive &&
      _foreground &&
      !_still &&
      _hive.heroTrailerAutoplay &&
      !(PlayerDock.onPhone && PlayerDock.instance.isDocked);

  /// Guards against a resolve finishing after this page is gone, and against
  /// two starts racing when `active` flickers during a scroll.
  int _token = 0;

  HiveService get _hive => getIt<HiveService>();

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    WidgetsBinding.instance.addObserver(this);
    _hive.heroTrailerAutoplayChanged.addListener(_onSettingChanged);
    PlayerDock.instance.addListener(_onDockChanged);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Detail stays mounted behind the reader/player and on shell tabs.
    // Muting does not stop its decoder: release the preview when covered.
    _routeActive =
        (ModalRoute.isCurrentOf(context) ?? true) &&
        TickerMode.valuesOf(context).enabled;
    _readMotion();
    _syncPlayback();
  }

  @override
  void didChangeAccessibilityFeatures() {
    _readMotion();
    _syncPlayback();
  }

  void _readMotion() {
    final features =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    _still =
        MediaQuery.disableAnimationsOf(context) ||
        wantsLessMotion(features) ||
        !features.autoPlayVideos;
  }

  @override
  void didUpdateWidget(covariant HeroTrailerPreview old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) _teardown();
    _syncPlayback();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncPlayback();
  }

  void _onSettingChanged() => _syncPlayback();

  void _onDockChanged() {
    if (PlayerDock.onPhone) _syncPlayback();
  }

  void _syncPlayback() {
    if (_canPlay) {
      if (_leaving) {
        _leaving = false;
        _fade.forward();
        unawaited(_controller?.play());
      }
      _maybeSchedule();
    } else if (_allowed && _controller != null) {
      _leave();
    } else {
      // Invalidates pending resolution/initialization as well as an active codec.
      _teardown();
    }
  }

  void _maybeSchedule() {
    if (!_canPlay || _starting || _controller != null || _startTimer != null) {
      return;
    }
    // Named, because "the trailer never appears" has four possible causes and
    // three of them are silent gates. Without this the only way to tell a
    // switched-off setting from a scrolled-away header from a title TMDB does
    // not know is to read the source.
    if (!widget.active) {
      debugPrint('[trailer] not scheduled: header is not active');
      return;
    }
    if (!_hive.heroTrailerAutoplay) {
      debugPrint('[trailer] not scheduled: autoplay is off in settings');
      return;
    }

    _startTimer = Timer(HeroTrailerPreview.startDelay, () {
      _startTimer = null;
      unawaited(_start());
    });
  }

  Future<void> _start() async {
    if (!_canPlay || _starting) return;
    final token = ++_token;
    _starting = true;
    PlayerController? controller;
    try {
      final trailer = await getIt<TrailerService>().resolveFor(widget.query);
      if (trailer == null || !_canPlay || token != _token) return;
      controller = PlayerController.networkUrl(
        Uri.parse(trailer.streamUrl),
        // Silent until asked: opening a title must not stop the viewer's music.
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await controller.initialize();
      if (!_canPlay || token != _token) return;
      await controller.setVolume(0);
      await controller.setLooping(true);
      if (!_canPlay || token != _token) return;
      await controller.play();
      if (!_canPlay || token != _token) return;
      _controller = controller;
      controller = null; // Ownership transferred to this widget's teardown.
      _muted = true;
      setState(() {});
      unawaited(_fade.forward(from: 0));
    } catch (e) {
      debugPrint('[trailer] resolved but would not play: $e');
    } finally {
      // A late future releases its own codec, never overwrites a newer one.
      await controller?.dispose();
      if (token == _token) _starting = false;
    }
  }

  void _leave() {
    if (_leaving) return;
    _leaving = true;
    unawaited(_controller?.pause());
    _fade.reverse().then((_) {
      if (mounted && _leaving) _teardown();
    });
  }

  void _teardown() {
    _token++;
    _starting = false;
    _leaving = false;
    _startTimer?.cancel();
    _startTimer = null;
    final c = _controller;
    _controller = null;
    _fade.value = 0;
    if (mounted && c != null) setState(() {});
    unawaited(c?.dispose());
    SoloSound.release(this);
  }

  void _toggleMute() {
    final c = _controller;
    if (c == null) return;
    setState(() => _muted = !_muted);
    unawaited(c.setVolume(_muted ? 0 : 1));
    if (!_muted) SoloSound.take(this, _hush);
  }

  void _hush() {
    if (mounted && !_muted) _toggleMute();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hive.heroTrailerAutoplayChanged.removeListener(_onSettingChanged);
    PlayerDock.instance.removeListener(_onDockChanged);
    _startTimer?.cancel();
    _fade.dispose();
    unawaited(_controller?.dispose());
    SoloSound.release(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final over = widget.over;
    final mute = controller == null
        ? null
        : FadeTransition(
            opacity: _fade,
            child: _MuteButton(muted: _muted, onTap: _toggleMute),
          );

    return Stack(
      fit: StackFit.expand,
      children: [
        // The poster stays underneath for the whole preview, so a trailer
        // that stalls or ends leaves the page looking as it did before.
        if (controller != null)
          FadeTransition(
            key: const ValueKey('video'),
            opacity: _fade,
            child: FittedBox(
              fit: BoxFit.cover,
              clipBehavior: Clip.hardEdge,
              child: SizedBox(
                width: controller.value.size.width,
                height: controller.value.size.height,
                child: controller.buildView(),
              ),
            ),
          ),
        if (over != null)
          KeyedSubtree(key: const ValueKey('over'), child: over(context, mute)),
      ],
    );
  }
}

/// The one control a preview gets.
///
/// Small and low-contrast on purpose: it sits over artwork, and the trailer is
/// something the page is offering rather than something it is asking about.
class _MuteButton extends StatelessWidget {
  const _MuteButton({required this.muted, required this.onTap});

  final bool muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: muted ? 'detail.trailer_unmute'.tr() : 'detail.trailer_mute'.tr(),
      child: InkResponse(
        mouseCursor: clickCursor,
        onTap: onTap,
        radius: 22,
        child: SizedBox.square(
          dimension: 44,
          child: Center(
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
              child: Icon(
                muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                size: 18,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
