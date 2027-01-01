import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/side_scroll.dart';
import 'package:soplay/features/moments/data/moments_service.dart';
import 'package:soplay/features/moments/domain/moment.dart';
import 'package:soplay/features/moments/presentation/moment_actions.dart';
import 'package:soplay/features/moments/presentation/moment_card.dart';

/// The scenes saved from one title, on its own page. Nothing when there are
/// none.
class TitleMoments extends StatefulWidget {
  const TitleMoments({super.key, required this.urls, required this.onPlay});

  /// Every address the title may be saved under.
  final Set<String> urls;
  final ValueChanged<Moment> onPlay;

  @override
  State<TitleMoments> createState() => _TitleMomentsState();
}

class _TitleMomentsState extends State<TitleMoments> {
  static const double _width = 176;

  final MomentsService _moments = getIt<MomentsService>();

  @override
  void initState() {
    super.initState();
    unawaited(
      _moments.open().then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: _moments.revision,
    builder: (context, _, _) {
      final own = _moments.of(widget.urls);
      if (own.isEmpty) return const SizedBox(width: double.infinity);
      final caption = own.any((m) => m.episode != null)
          ? momentCaptionHeight(context, withTitle: false)
          : 0.0;
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Text(
                'moments.title'.tr(),
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            SizedBox(
              height: _width * 9 / 16 + caption,
              child: SideScroll(
                captionHeight: caption,
                builder: (scroll) => ListView.separated(
                  controller: scroll,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: own.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, i) => SizedBox(
                    width: _width,
                    child: MomentCard(
                      moment: own[i],
                      withTitle: false,
                      onTap: () => widget.onPlay(own[i]),
                      onLongPress: () => showMomentActions(
                        context,
                        own[i],
                        onTitlePage: true,
                        onPlay: () => widget.onPlay(own[i]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
