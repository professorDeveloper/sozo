import 'dart:ui';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/edition/title_address.dart';
import 'package:soplay/core/extensions/provider_media_kind.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/app_buttons.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:url_launcher/url_launcher.dart';

/// In place of Play on a title this build has nothing to play for: says so,
/// and leads to where the title can be watched.
class NotHereCard extends StatelessWidget {
  const NotHereCard({super.key, required this.detail, required this.onSave});

  final DetailEntity detail;
  final VoidCallback onSave;

  Future<void> _whereToWatch(BuildContext context) async {
    final router = GoRouter.of(context);
    final page = whereToWatch(
      detail,
      country: PlatformDispatcher.instance.locale.countryCode ?? '',
    );
    var opened = false;
    if (page != null) {
      try {
        opened = await launchUrl(page, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    if (!opened) await router.push('/watch-services');
  }

  @override
  Widget build(BuildContext context) {
    final reading =
        detail.provider.opensReader || (detail.record?.isManga ?? false);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            (reading ? 'edition.not_here_read' : 'edition.not_here').tr(),
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            (reading ? 'edition.not_here_read_body' : 'edition.not_here_body')
                .tr(),
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (!reading)
                AppPrimaryButton(
                  label: 'edition.where_to_watch'.tr(),
                  icon: Icons.connected_tv_rounded,
                  expand: false,
                  onPressed: () => _whereToWatch(context),
                ),
              AppSecondaryButton(
                label: 'detail.add_to_list'.tr(),
                icon: Icons.bookmark_add_outlined,
                expand: false,
                onPressed: onSave,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
