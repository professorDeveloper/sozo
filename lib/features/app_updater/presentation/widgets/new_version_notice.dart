import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/app_updater/data/desktop_release.dart';

/// "New version 3.3.0 · Download" in a computer's title strip; nothing while
/// the app is the newest there is.
class NewVersionNotice extends StatelessWidget {
  const NewVersionNotice({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: DesktopRelease.newer,
    builder: (context, release, _) {
      if (release == null) return const SizedBox.shrink();
      // Said again when the language changes: the strip itself never rebuilds.
      Localizations.localeOf(context);
      return TapArea(
        onTap: release.open,
        radius: 6,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Text.rich(
            TextSpan(
              text: '${'update.new_version'.tr(args: [release.version])}  ·  ',
              children: [
                TextSpan(
                  text: 'detail.download_action'.tr(),
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            maxLines: 1,
            style: const TextStyle(color: AppColors.textHint, fontSize: 12),
          ),
        ),
      );
    },
  );
}
