import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/system/whats_new.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/theme/app_theme.dart';
import 'package:soplay/features/my_list/domain/entities/list_folder.dart';

/// Asks what a folder is to be called. Null when put away.
Future<String?> askFolderName(
  BuildContext context, {
  required FolderIssue? Function(String name) check,
  String initial = '',
  bool renaming = false,
}) => showAdaptiveModal<String>(
  context: context,
  backgroundColor: AppColors.surface,
  isScrollControlled: true,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  ),
  builder: (_) =>
      _FolderNameSheet(check: check, initial: initial, renaming: renaming),
);

class _FolderNameSheet extends StatefulWidget {
  const _FolderNameSheet({
    required this.check,
    required this.initial,
    required this.renaming,
  });

  final FolderIssue? Function(String name) check;
  final String initial;
  final bool renaming;

  @override
  State<_FolderNameSheet> createState() => _FolderNameSheetState();
}

class _FolderNameSheetState extends State<_FolderNameSheet> {
  // Selected, so typing replaces it.
  late final TextEditingController _name =
      TextEditingController(text: widget.initial)
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: widget.initial.length,
        );

  @override
  void initState() {
    super.initState();
    unawaited(WhatsNew.markSeen('list_folders'));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    if (widget.check(_name.text) != null) return;
    Navigator.of(context).pop(ListFolder.cleanName(_name.text));
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            (widget.renaming ? 'my_list.folder_rename' : 'my_list.folder_new')
                .tr(),
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 14),
          ValueListenableBuilder(
            valueListenable: _name,
            builder: (context, value, _) {
              final issue = widget.check(value.text);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _name,
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    textCapitalization: TextCapitalization.sentences,
                    inputFormatters: [
                      LengthLimitingTextInputFormatter(ListFolder.maxName),
                    ],
                    decoration: InputDecoration(
                      hintText: 'my_list.folder_name'.tr(),
                      errorText: issue == FolderIssue.blankName
                          ? null
                          : folderIssueText(issue),
                      errorMaxLines: 3,
                    ),
                    onSubmitted: (_) => _done(),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: issue == null ? _done : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      disabledBackgroundColor: Colors.white.withValues(
                        alpha: 0.12,
                      ),
                      minimumSize: const Size(0, kButtonHeight),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      (widget.renaming
                              ? 'general.save'
                              : 'my_list.folder_create')
                          .tr(),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
}

String? folderIssueText(FolderIssue? issue) => switch (issue) {
  FolderIssue.nameTaken => 'my_list.folder_taken'.tr(),
  FolderIssue.longName => 'my_list.folder_long'.tr(
    args: ['${ListFolder.maxName}'],
  ),
  FolderIssue.tooManyFolders => 'my_list.folder_limit'.tr(
    args: ['${ListFolder.maxFolders}'],
  ),
  FolderIssue.full => 'my_list.folder_full'.tr(
    args: ['${ListFolder.maxItems}'],
  ),
  FolderIssue.blankName || null => null,
};
