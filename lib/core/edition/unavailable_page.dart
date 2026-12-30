import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/navigation/app_tab.dart';
import 'package:soplay/core/navigation/nav_controller.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/app_buttons.dart';

/// Where an address this build has no page for ends up.
class UnavailablePage extends StatelessWidget {
  const UnavailablePage({super.key});

  void _search(BuildContext context) {
    context.go('/main');
    getIt<NavController>().goToId(TabId.search);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/main'),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(32, 12, 32, 48),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.do_not_disturb_on_outlined,
                  color: AppColors.textHint,
                  size: 48,
                ),
                const SizedBox(height: 16),
                Text(
                  'edition.unavailable'.tr(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'edition.unavailable_body'.tr(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 24),
                AppPrimaryButton(
                  label: 'edition.search_catalogue'.tr(),
                  icon: Icons.search_rounded,
                  onPressed: () => _search(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
