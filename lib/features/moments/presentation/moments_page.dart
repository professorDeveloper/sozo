import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/system/whats_new.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/moments/data/moments_service.dart';
import 'package:soplay/features/moments/domain/moment.dart';
import 'package:soplay/features/moments/presentation/moment_actions.dart';
import 'package:soplay/features/moments/presentation/moment_card.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';

/// Every scene the viewer saved, newest first.
class MomentsPage extends StatefulWidget {
  const MomentsPage({super.key});

  @override
  State<MomentsPage> createState() => _MomentsPageState();
}

class _MomentsPageState extends State<MomentsPage> {
  final MomentsService _moments = getIt<MomentsService>();

  @override
  void initState() {
    super.initState();
    unawaited(WhatsNew.markSeen('moments'));
    unawaited(
      _moments.open().then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final side = columnMargin(context, width: 1100);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        title: Text('moments.title'.tr()),
      ),
      body: ValueListenableBuilder<int>(
        valueListenable: _moments.revision,
        builder: (context, _, _) {
          final all = _moments.visible(
            isPrivate: getIt<PrivateListService>().contains,
          );
          if (all.isEmpty) return const _Empty();
          return LayoutBuilder(
            builder: (context, box) {
              const gap = 14.0;
              final room = box.maxWidth - 2 * (16 + side);
              final across = (room / 240).ceil().clamp(2, 6);
              final width = (room - gap * (across - 1)) / across;
              return GridView.builder(
                padding: EdgeInsets.fromLTRB(
                  16 + side,
                  8,
                  16 + side,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: across,
                  crossAxisSpacing: gap,
                  mainAxisSpacing: gap,
                  mainAxisExtent: width * 9 / 16 + momentCaptionHeight(context),
                ),
                itemCount: all.length,
                itemBuilder: (context, i) => _card(context, all[i]),
              );
            },
          );
        },
      ),
    );
  }

  Widget _card(BuildContext context, Moment moment) => MomentCard(
    key: ValueKey(moment.id),
    moment: moment,
    onTap: () => openMoment(context, moment),
    onLongPress: () => showMomentActions(
      context,
      moment,
      onPlay: () => openMoment(context, moment),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.bookmark_add_outlined,
            size: 44,
            color: AppColors.textHint,
          ),
          const SizedBox(height: 14),
          Text(
            'moments.empty'.tr(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'moments.empty_hint'.tr(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ],
      ),
    ),
  );
}
