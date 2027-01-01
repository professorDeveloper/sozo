import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/deeplink/deeplink_links.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/system/share_sheet.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/action_sheet.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/moments/data/moments_service.dart';
import 'package:soplay/features/moments/domain/moment.dart';

enum _Action { play, title, share, remove }

void openMoment(BuildContext context, Moment moment, {bool play = true}) {
  context.push(
    '/detail',
    extra: DetailArgs(
      contentUrl: moment.contentUrl,
      provider: moment.provider,
      preview: MovieEntity.brief(
        title: moment.title,
        url: moment.contentUrl,
        provider: moment.provider,
        thumbnail: moment.thumbnail,
      ),
      autoPlay: play,
      startEpisode: play ? moment.episode : null,
      startPositionMs: play ? moment.positionMs : null,
    ),
  );
}

/// What a long press on a moment offers. [onTitlePage] leaves out the way to
/// the page it is already on.
Future<void> showMomentActions(
  BuildContext context,
  Moment moment, {
  required VoidCallback onPlay,
  bool onTitlePage = false,
}) async {
  final picked = await showActionSheet<_Action>(
    context,
    title: '${moment.title} · ${momentTime(moment.at)}',
    actions: [
      SheetAction(
        value: _Action.play,
        icon: Icons.play_arrow_rounded,
        label: 'moments.play'.tr(),
      ),
      if (!onTitlePage)
        SheetAction(
          value: _Action.title,
          icon: Icons.info_outline_rounded,
          label: 'moments.open_title'.tr(),
        ),
      // A link names the source's own address, which the store build's
      // libraries keep to themselves.
      if (!kStoreEdition)
        SheetAction(
          value: _Action.share,
          icon: Icons.ios_share_rounded,
          label: 'moments.share'.tr(),
        ),
      SheetAction(
        value: _Action.remove,
        icon: Icons.delete_outline_rounded,
        iconColor: AppColors.error,
        label: 'moments.remove'.tr(),
      ),
    ],
  );
  if (picked == null || !context.mounted) return;
  switch (picked) {
    case _Action.play:
      onPlay();
    case _Action.title:
      openMoment(context, moment, play: false);
    case _Action.share:
      unawaited(
        ShareSheet.of(context).text(
          '${moment.title} · ${momentTime(moment.at)}\n'
          '${buildShareLink(contentUrl: moment.contentUrl, provider: moment.provider, episode: moment.episode, position: moment.at)}',
          subject: moment.title,
        ),
      );
    case _Action.remove:
      unawaited(getIt<MomentsService>().remove(moment.id));
  }
}
