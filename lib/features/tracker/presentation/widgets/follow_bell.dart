import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/anilist/data/anilist_link_store.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_action.dart';
import 'package:soplay/features/mal/data/mal_link_store.dart';
import 'package:soplay/features/notifications/data/services/notification_service.dart';
import 'package:soplay/features/notifications/presentation/widgets/animated_bell.dart';
import 'package:soplay/features/notifications/presentation/widgets/notification_priming.dart';
import 'package:soplay/features/tracker/data/follow_service.dart';
import 'package:soplay/features/tracker/domain/entities/followed_title.dart';
import 'package:soplay/features/tracker/domain/follow_coverage.dart';
import 'package:soplay/features/tracker/presentation/widgets/release_labels.dart';

/// The follow record for [d], with every id this device can put a name to.
///
/// The ids are what let the server watch a title for us: an AniList id makes
/// an anime checkable from AniList's schedule, a TMDB id a show from TMDB's.
/// They come from the catalogue record when the page has one, and otherwise
/// from a tracker link the user already made for this title.
FollowedTitle followedTitleFor(DetailEntity d) {
  final record = d.record;
  final provider = d.provider;
  int? anilistId = record?.anilistId;
  int? malId = record?.malId;
  try {
    anilistId ??= getIt<AnilistLinkStore>()
        .get(provider, d.contentUrl)
        ?.mediaId;
  } catch (_) {}
  try {
    malId ??= getIt<MalLinkStore>().get(provider, d.contentUrl)?.mediaId;
  } catch (_) {}
  final tmdbUrl = RegExp(
    r'themoviedb\.org/(tv|movie)/(\d+)',
  ).firstMatch(d.contentUrl);
  final tmdbId = record?.tmdbId ?? int.tryParse(tmdbUrl?.group(2) ?? '');
  final tmdbKind = tmdbId == null
      ? null
      : tmdbUrl?.group(1) ?? (d.isSerial ? 'tv' : 'movie');
  return FollowedTitle(
    contentUrl: d.contentUrl,
    provider: provider,
    title: d.title,
    thumbnail: d.thumbnail ?? '',
    year: d.year,
    addedAt: DateTime.now().millisecondsSinceEpoch,
    mode: provider.contentMode.id,
    anilistId: anilistId,
    malId: malId,
    tmdbId: tmdbId,
    tmdbKind: tmdbKind,
    nextAiringAt: record?.nextAiringAt?.millisecondsSinceEpoch,
    nextAiringEpisode: record?.nextEpisode,
  );
}

/// Whether notifications about [title] can arrive on this device at all.
bool canAnnounce(FollowedTitle title) => FollowCoverage.canAnnounce(
  title,
  pushReaches: NotificationService.pushReaches,
);

/// Follows or unfollows [d]. A new follow is where notifications start to
/// matter, so it is also where they are asked for — once, behind the priming
/// sheet, and not again for a while after a "Not now".
///
/// [aliases] are the other addresses it may be followed under.
Future<bool> toggleFollow(
  BuildContext context,
  DetailEntity d, {
  Iterable<String> aliases = const [],
}) async {
  final service = getIt<FollowService>();
  final url = service.addressOf(d.contentUrl, aliases);
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (service.isFollowed(url)) {
    final was = service.get(url);
    await service.unfollow(url);
    HapticFeedback.selectionClick();
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('detail.following_off'.tr()),
          behavior: SnackBarBehavior.floating,
          action: was == null
              ? null
              : SnackBarAction(
                  label: 'tracker.undo'.tr(),
                  onPressed: () => unawaited(service.follow(was)),
                ),
        ),
      );
    return false;
  }
  final title = followedTitleFor(d);
  await service.follow(title);
  HapticFeedback.mediumImpact();
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('detail.following_on'.tr()),
        behavior: SnackBarBehavior.floating,
      ),
    );
  if (context.mounted && canAnnounce(title)) {
    await showNotificationPriming(context, titleHint: d.title);
  }
  return true;
}

/// Mute, unmute or unfollow — the long-press menu of the bell.
Future<void> showFollowMenu(
  BuildContext context,
  DetailEntity d, {
  Iterable<String> aliases = const [],
}) async {
  final service = getIt<FollowService>();
  final url = service.addressOf(d.contentUrl, aliases);
  if (!service.isFollowed(url)) {
    await toggleFollow(context, d);
    return;
  }
  await showAdaptiveModal<void>(
    context: context,
    backgroundColor: AppColors.surface,
    builder: (ctx) => _FollowMenu(detail: d, url: url),
  );
}

/// Follow, with the state spelled out: "Follow", "Following", "Muted".
///
/// Tap follows; once following, tap opens the menu that mutes this one title
/// or unfollows it.
class FollowAction extends StatelessWidget {
  const FollowAction({
    super.key,
    required this.detail,
    this.aliases = const {},
  });

  final DetailEntity detail;
  final Set<String> aliases;

  @override
  Widget build(BuildContext context) {
    final service = getIt<FollowService>();
    return ListenableBuilder(
      listenable: service.revision,
      builder: (context, _) {
        final title = service.get(
          service.addressOf(detail.contentUrl, aliases),
        );
        final state = title == null
            ? BellState.off
            : title.notify
            ? BellState.on
            : BellState.muted;
        final on = state == BellState.on;
        return DetailAction(
          iconWidget: AnimatedBell(
            state: state,
            color: on ? AppColors.primary : AppColors.textPrimary,
            size: 22,
          ),
          active: on,
          label: switch (state) {
            BellState.off => 'release_notify.follow'.tr(),
            BellState.on => 'release_notify.following'.tr(),
            BellState.muted => 'release_notify.muted'.tr(),
          },
          onTap: () => showFollowMenu(context, detail, aliases: aliases),
          onLongPress: () => showFollowMenu(context, detail, aliases: aliases),
        );
      },
    );
  }
}

/// When the next episode of a followed title airs, if that is known.
class NextAiringLine extends StatelessWidget {
  const NextAiringLine({
    super.key,
    required this.detail,
    this.aliases = const {},
  });

  final DetailEntity detail;
  final Set<String> aliases;

  @override
  Widget build(BuildContext context) {
    final service = getIt<FollowService>();
    return ListenableBuilder(
      listenable: service.revision,
      builder: (context, _) {
        final title = service.get(
          service.addressOf(detail.contentUrl, aliases),
        );
        final hint = title == null
            ? null
            : nextAiringHint(
                title,
                reading: detail.provider.contentMode != ContentMode.video,
              );
        if (hint == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(
            children: [
              const Icon(
                Icons.schedule_rounded,
                size: 14,
                color: AppColors.textHint,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FollowMenu extends StatefulWidget {
  const _FollowMenu({required this.detail, required this.url});

  final DetailEntity detail;
  final String url;

  @override
  State<_FollowMenu> createState() => _FollowMenuState();
}

class _FollowMenuState extends State<_FollowMenu> {
  final FollowService _service = getIt<FollowService>();
  late final FollowedTitle? _title = _service.get(widget.url);
  late bool _notify = _title?.notify ?? true;

  Future<void> _setNotify(bool on) async {
    HapticFeedback.selectionClick();
    setState(() => _notify = on);
    await _service.setNotify(widget.url, on);
    if (on && mounted) {
      await showNotificationPriming(context, titleHint: widget.detail.title);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reading = widget.detail.provider.contentMode != ContentMode.video;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 10),
              child: Text(
                widget.detail.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (_title == null || canAnnounce(_title))
              SwitchListTile(
                value: _notify,
                onChanged: _setNotify,
                secondary: AnimatedBell(
                  state: _notify ? BellState.on : BellState.muted,
                  color: _notify ? AppColors.primary : AppColors.textSecondary,
                ),
                title: Text(
                  reading
                      ? 'release_notify.notify_on_reading'.tr()
                      : 'release_notify.notify_on'.tr(),
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'release_notify.notify_on_desc'.tr(),
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ),
            ListTile(
              leading: const Icon(
                Icons.remove_circle_outline_rounded,
                color: AppColors.errorLight,
              ),
              title: Text(
                'release_notify.unfollow'.tr(),
                style: const TextStyle(
                  color: AppColors.errorLight,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onTap: () async {
                Navigator.of(context).pop();
                await _service.unfollow(widget.url);
                HapticFeedback.selectionClick();
              },
            ),
          ],
        ),
      ),
    );
  }
}
