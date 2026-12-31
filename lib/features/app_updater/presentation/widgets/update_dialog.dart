import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/system/star_prompt.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/tv/tv.dart';
import 'package:soplay/core/widgets/capsule_button.dart';
import 'package:soplay/features/app_updater/domain/entities/app_version_check.dart';
import 'package:soplay/features/app_updater/presentation/widgets/notes_scroller.dart';
import 'package:soplay/features/app_updater/presentation/widgets/release_notes_view.dart';
import 'package:url_launcher/url_launcher.dart';

/// Whether the viewer wants the update now. Null or false: not now.
Future<bool?> showUpdateDialog(BuildContext context, AppVersionCheck check) =>
    showDialog<bool>(
      context: context,
      builder: (_) => _UpdateDialog(check: check),
    );

class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog({required this.check});

  final AppVersionCheck check;

  @override
  Widget build(BuildContext context) {
    final notes = check.releaseNotes?.trim() ?? '';
    final onApple = Theme.of(context).platform == TargetPlatform.iOS;
    final canOpen = !onApple || (check.storeUrl ?? '').isNotEmpty;
    void answer(bool now) => Navigator.of(context).pop(now);

    return Dialog(
      backgroundColor: AppColors.surface,
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isTvPlatform ? 620 : 440,
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: NotesScroller(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'update.available_title'.tr(),
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 14),
                      ReleaseNotesView(
                        text: notes.isEmpty
                            ? 'update.available_body'.tr()
                            : notes,
                      ),
                      if (!isTvPlatform) const _StarOnGitHubButton(),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 10,
                overflowSpacing: 10,
                overflowAlignment: OverflowBarAlignment.end,
                overflowDirection: VerticalDirection.up,
                children: [
                  if (canOpen)
                    CapsuleButton(
                      label: 'update.later'.tr(),
                      onTap: () => answer(false),
                    ),
                  CapsuleButton(
                    label: !canOpen
                        ? 'general.ok'.tr()
                        : (onApple ? 'update.open_store' : 'update.now').tr(),
                    main: true,
                    autofocus: true,
                    onTap: () => answer(canOpen),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StarOnGitHubButton extends StatelessWidget {
  const _StarOnGitHubButton();

  Future<void> _star() async {
    await StarPrompt.answered();
    try {
      await launchUrl(
        Uri.parse(AppConstants.sozoRepoUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: _star,
    icon: const Icon(Icons.star_rounded, size: 16),
    label: Text('star.update_button'.tr()),
    style: TextButton.styleFrom(
      foregroundColor: AppColors.textHint,
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, 44),
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
    ),
  );
}
