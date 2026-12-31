import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/capsule_button.dart';
import 'package:soplay/features/app_updater/domain/entities/app_version_check.dart';
import 'package:soplay/features/app_updater/presentation/widgets/notes_scroller.dart';
import 'package:soplay/features/app_updater/presentation/widgets/release_notes_view.dart';

class ForceUpdatePage extends StatelessWidget {
  const ForceUpdatePage({
    super.key,
    required this.check,
    required this.onUpdate,
  });

  final AppVersionCheck check;
  final Future<void> Function(BuildContext context) onUpdate;

  @override
  Widget build(BuildContext context) {
    final onApple = Theme.of(context).platform == TargetPlatform.iOS;
    final notes = check.releaseNotes?.trim() ?? '';

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, space) => NotesScroller(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: space.maxHeight,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
                            child: _words(notes),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!onApple || (check.storeUrl ?? '').isNotEmpty)
                          CapsuleButton(
                            label:
                                (onApple ? 'update.open_store' : 'update.now')
                                    .tr(),
                            main: true,
                            autofocus: true,
                            onTap: () => onUpdate(context),
                          ),
                        // iOS does not let an app close itself.
                        if (!onApple) ...[
                          const SizedBox(height: 10),
                          CapsuleButton(
                            label: 'update.exit_app'.tr(),
                            onTap: SystemNavigator.pop,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _words(String notes) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Container(
        width: 76,
        height: 76,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.1),
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.system_update_alt_rounded,
          color: AppColors.textPrimary,
          size: 34,
        ),
      ),
      const SizedBox(height: 22),
      Text(
        'update.required_title'.tr(),
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: AppColors.textPrimary,
          fontSize: 24,
          fontWeight: FontWeight.w800,
          height: 1.25,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        'update.required_body'.tr(),
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: AppColors.textSecondary,
          fontSize: 14.5,
          height: 1.42,
        ),
      ),
      if (notes.isNotEmpty) ...[
        const SizedBox(height: 24),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(18),
          ),
          child: ReleaseNotesView(text: notes),
        ),
      ],
    ],
  );
}
