import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/core/trailer/trailer_query.dart';
import 'package:soplay/core/trailer/trailer_service.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/features/detail/domain/entities/player_args.dart';
import 'package:soplay/features/detail/domain/entities/video_source_entity.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_action.dart';
import 'package:url_launcher/url_launcher.dart';

/// The trailer action under Play, shown only once a trailer has been found.
///
/// ## Why it appears rather than being there
///
/// A button that is always visible and sometimes says "no trailer found" is a
/// promise the page cannot keep; every title with no trailer becomes a dead
/// end somebody tapped. Nothing the page has when it loads settles it: a
/// provider without a TMDB id does not know whether a trailer exists until the
/// backend has matched the name, and even a named video may not be PLAYABLE —
/// one that has been taken down resolves to nothing. So the button waits for a
/// URL it can actually open, and appears only then.
class TrailerAction extends StatefulWidget {
  const TrailerAction({super.key, required this.detail});

  final DetailEntity detail;

  /// Leaves the first moments of the page to its poster and its data.
  static const Duration startDelay = Duration(milliseconds: 400);

  /// A stream that takes longer than this leaves its place to YouTube's page
  /// until it comes.
  static const Duration pageAfter = Duration(seconds: 3);

  @override
  State<TrailerAction> createState() => _TrailerActionState();
}

class _TrailerActionState extends State<TrailerAction> {
  TrailerResult? _trailer;

  /// Where it can be watched when it does not play here.
  Uri? _page;
  bool _opening = false;
  Timer? _start;
  Timer? _late;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start = Timer(TrailerAction.startDelay, _lookup);
    });
  }

  @override
  void dispose() {
    _start?.cancel();
    _late?.cancel();
    super.dispose();
  }

  Future<void> _lookup() async {
    // Which video this is, and whether there is one at all, is the service's
    // question: it has the catalogue's id when there is one and asks the
    // backend by name when there is not. A null answer leaves the button
    // absent, which is what it already did for a video that would not resolve.
    final query = widget.detail.trailerQuery;
    if (kStoreEdition) return _offerPage(query);
    _late = Timer(TrailerAction.pageAfter, () => _offerPage(query));
    final result = await getIt<TrailerService>().resolveFor(query);
    _late?.cancel();
    if (!mounted) return;
    if (result == null) return _offerPage(query);
    setState(() {
      _trailer = result;
      _page = null;
    });
  }

  Future<void> _offerPage(TrailerQuery query) async {
    if (isTvPlatform) return;
    final page = await getIt<TrailerService>().pageFor(query);
    if (mounted && _trailer == null) setState(() => _page = page);
  }

  Future<void> _openPage(Uri page) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = 'anilist.browser_failed'.tr();
    var opened = false;
    try {
      opened = await launchUrl(page, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened) messenger?.showSnackBar(SnackBar(content: Text(failed)));
  }

  Future<void> _open() async {
    final trailer = _trailer;
    if (trailer == null || _opening) return;
    // Guard the double tap: these URLs take a moment to hand over to the
    // player, and two taps used to push two players onto the stack.
    setState(() => _opening = true);

    // Awaited: the future completes when the player is popped. Without the
    // await the guard was lifted on the very next line — before the player
    // had even appeared — and a second tap still pushed a second player.
    await context.push(
      '/player',
      extra: PlayerArgs(
        title: trailer.title,
        provider: 'trailer',
        // The title's own poster, not YouTube's still. The player shows this
        // while the stream is being handed over, and a frame grabbed off the
        // trailer — or the grey placeholder standing in for one that failed to
        // load — is not what somebody who just tapped a film expects to see.
        thumbnail: widget.detail.thumbnail?.isNotEmpty == true
            ? widget.detail.thumbnail
            : trailer.thumbnail,
        movieUrl: trailer.streamUrl,
        type: 'mp4',
        headers: const {},
        videoSources: [
          VideoSourceEntity(
            quality: 'Trailer',
            videoUrl: trailer.streamUrl,
            isDefault: true,
            accessible: true,
            type: 'mp4',
          ),
        ],
        // A trailer is not something to save, resume or count as watched. It
        // has no content url, so history has nothing to key on either.
        showDownloadAction: false,
      ),
    );

    // Re-enabled on the way back rather than after a delay, so the button is
    // never live while the player is still on screen.
    if (mounted) setState(() => _opening = false);
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    if (_trailer == null && page == null) return const SizedBox.shrink();
    return DetailAction(
      icon: page == null ? Icons.movie_outlined : Icons.smart_display_outlined,
      label: 'detail.trailer_action'.tr(),
      onTap: page == null ? _open : () => _openPage(page),
    );
  }
}
