import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/action_sheet.dart';
import 'package:soplay/core/widgets/app_chip.dart';
import 'package:soplay/core/widgets/new_mark.dart';
import 'package:soplay/features/my_list/data/datasources/list_folder_store.dart';
import 'package:soplay/features/my_list/domain/entities/list_folder.dart';
import 'package:soplay/features/my_list/presentation/widgets/folder_name_sheet.dart';

/// The viewer's folders over My List: a tap narrows the page to one, holding
/// it renames or deletes it.
class FolderBar extends StatelessWidget {
  const FolderBar({
    super.key,
    required this.store,
    required this.folders,
    required this.countOf,
    required this.picked,
    required this.onPick,
  });

  final ListFolderStore store;
  final List<ListFolder> folders;

  /// How many titles picking a folder shows.
  final int Function(ListFolder folder) countOf;
  final String? picked;
  final ValueChanged<String?> onPick;

  Future<void> _new(BuildContext context) async {
    if (folders.length >= ListFolder.maxFolders) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(folderIssueText(FolderIssue.tooManyFolders)!)),
        );
      return;
    }
    final name = await askFolderName(context, check: store.check);
    if (name == null) return;
    final folder = await store.create(name);
    if (folder != null && context.mounted) onPick(folder.id);
  }

  Future<void> _manage(BuildContext context, ListFolder folder) async {
    final rename = await showActionSheet<bool>(
      context,
      title: folder.name,
      actions: [
        SheetAction(
          value: true,
          icon: Icons.edit_outlined,
          label: 'my_list.folder_rename'.tr(),
        ),
        SheetAction(
          value: false,
          icon: Icons.delete_outline_rounded,
          label: 'my_list.folder_delete'.tr(),
          hint: 'my_list.folder_delete_note'.tr(),
        ),
      ],
    );
    if (rename == null || !context.mounted) return;
    if (!rename) {
      if (await _confirmDelete(context, folder)) await store.delete(folder.id);
      return;
    }
    final name = await askFolderName(
      context,
      check: (name) => store.check(name, renaming: folder.id),
      initial: folder.name,
      renaming: true,
    );
    if (name != null && name != folder.name) {
      await store.rename(folder.id, name);
    }
  }

  static Future<bool> _confirmDelete(
    BuildContext context,
    ListFolder folder,
  ) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            'my_list.folder_delete_title'.tr(args: [folder.name]),
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Text(
            'my_list.folder_delete_note'.tr(),
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 14,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                'general.cancel'.tr(),
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(
                'general.delete'.tr(),
                style: const TextStyle(
                  color: AppColors.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) => AppChipRow(
    bottom: 10,
    chips: [
      if (folders.isNotEmpty)
        AppChip(
          label: 'my_list.status_all'.tr(),
          selected: picked == null,
          onTap: () => onPick(null),
        ),
      for (final folder in folders)
        ConstrainedBox(
          key: ValueKey(folder.id),
          constraints: const BoxConstraints(maxWidth: 280),
          child: AppChip(
            icon: Icons.folder_outlined,
            label: folder.name,
            count: countOf(folder),
            selected: picked == folder.id,
            onTap: () => onPick(folder.id),
            onMore: () => _manage(context, folder),
          ),
        ),
      Stack(
        children: [
          AppChip(
            icon: Icons.add_rounded,
            label: 'my_list.folder_new'.tr(),
            onTap: () => _new(context),
          ),
          const PositionedDirectional(
            top: 4,
            end: 8,
            child: NewDot(['list_folders']),
          ),
        ],
      ),
    ],
  );
}
