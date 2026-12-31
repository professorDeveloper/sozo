import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/sheet_check.dart';
import 'package:soplay/features/my_list/data/datasources/list_folder_store.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/entities/list_folder.dart';
import 'package:soplay/features/my_list/domain/usecases/add_favorite_usecase.dart';
import 'package:soplay/features/my_list/presentation/widgets/folder_name_sheet.dart';

/// The folders [title] is in and could be in. A tick saves it to My List too.
///
/// [urls] are the other addresses the title goes by, and [names] what a new
/// folder might be called, the best first. Not for a private title.
Future<void> showAddToFolder(
  BuildContext context, {
  required FavoriteEntity title,
  Set<String> urls = const {},
  List<String> names = const [],
}) => showAdaptiveModal<void>(
  context: context,
  backgroundColor: AppColors.surface,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  ),
  builder: (_) => _AddToFolder(
    title: title,
    urls: {title.contentUrl, ...urls},
    names: names,
  ),
);

class _AddToFolder extends StatefulWidget {
  const _AddToFolder({
    required this.title,
    required this.urls,
    required this.names,
  });

  final FavoriteEntity title;
  final Set<String> urls;
  final List<String> names;

  @override
  State<_AddToFolder> createState() => _AddToFolderState();
}

class _AddToFolderState extends State<_AddToFolder> {
  final ListFolderStore _store = getIt<ListFolderStore>();
  late List<ListFolder> _folders = _store.folders();

  @override
  void initState() {
    super.initState();
    _store.revision.addListener(_reread);
  }

  @override
  void dispose() {
    _store.revision.removeListener(_reread);
    super.dispose();
  }

  void _reread() => setState(() => _folders = _store.folders());

  FavoriteEntity? get _saved => getIt<MyListLocalDataSource>()
      .getAll()
      .where((e) => widget.urls.contains(e.contentUrl))
      .firstOrNull;

  /// The address My List has the title under, or will have.
  FolderItem get _item {
    final entity = _saved ?? widget.title;
    return (provider: entity.provider, contentUrl: entity.contentUrl);
  }

  Future<void> _save() async {
    if (_saved == null) await getIt<AddFavoriteUseCase>()(widget.title);
  }

  Future<void> _toggle(ListFolder folder) async {
    if (folder.holds(widget.urls)) {
      await _store.take(folder.id, widget.urls);
    } else if (await _store.put(folder.id, _item, urls: widget.urls)) {
      await _save();
    }
  }

  Future<void> _new() async {
    final name = await askFolderName(
      context,
      check: _store.check,
      initial:
          widget.names.where((n) => _store.check(n) == null).firstOrNull ?? '',
    );
    if (name == null) return;
    if (await _store.create(name, withItem: _item) != null) await _save();
  }

  @override
  Widget build(BuildContext context) {
    final noRoom = _folders.length >= ListFolder.maxFolders;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'my_list.folder_add'.tr(),
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.title.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.add_rounded),
              title: Text('my_list.folder_new'.tr()),
              subtitle: noRoom
                  ? Text(
                      folderIssueText(FolderIssue.tooManyFolders)!,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    )
                  : null,
              onTap: noRoom ? null : () => unawaited(_new()),
            ),
            for (final folder in _folders)
              if (folder.holds(widget.urls))
                SheetCheck(
                  key: ValueKey(folder.id),
                  label: folder.name,
                  icon: Icons.folder_rounded,
                  checked: true,
                  onTap: () => unawaited(_toggle(folder)),
                )
              else
                SheetCheck(
                  key: ValueKey(folder.id),
                  label: folder.name,
                  icon: Icons.folder_outlined,
                  checked: false,
                  hint: folder.isFull
                      ? folderIssueText(FolderIssue.full)
                      : null,
                  onTap: folder.isFull
                      ? null
                      : () => unawaited(_toggle(folder)),
                ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
