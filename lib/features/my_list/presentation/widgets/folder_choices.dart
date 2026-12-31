import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/new_mark.dart';
import 'package:soplay/core/widgets/sheet_check.dart';
import 'package:soplay/features/my_list/data/datasources/list_folder_store.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/entities/list_folder.dart';
import 'package:soplay/features/my_list/domain/usecases/add_favorite_usecase.dart';
import 'package:soplay/features/my_list/presentation/widgets/folder_name_sheet.dart';

/// The folders [title] is in and could be in, as rows of a sheet. A tick saves
/// it to My List too. Not for a private title.
class FolderChoices extends StatefulWidget {
  const FolderChoices({
    super.key,
    required this.title,
    this.urls = const {},
    this.names = const [],
    this.folds = false,
    this.onChanged,
  });

  final FavoriteEntity title;

  /// The other addresses the title goes by.
  final Set<String> urls;

  /// What a new folder might be called, the best first.
  final List<String> names;

  /// Under one row that opens them, in a sheet that has more to say.
  final bool folds;

  final VoidCallback? onChanged;

  @override
  State<FolderChoices> createState() => _FolderChoicesState();
}

class _FolderChoicesState extends State<FolderChoices> {
  final ListFolderStore _store = getIt<ListFolderStore>();
  late List<ListFolder> _folders = _store.folders();
  late bool _open = !widget.folds || _folders.length <= 3;

  Set<String> get _urls => {widget.title.contentUrl, ...widget.urls};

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
      .where((e) => _urls.contains(e.contentUrl))
      .firstOrNull;

  /// The address My List has the title under, or will have.
  FolderItem get _item {
    final entity = _saved ?? widget.title;
    return (provider: entity.provider, contentUrl: entity.contentUrl);
  }

  Future<void> _save() async {
    if (_saved == null) await getIt<AddFavoriteUseCase>()(widget.title);
    if (mounted) widget.onChanged?.call();
  }

  Future<void> _toggle(ListFolder folder) async {
    if (folder.holds(_urls)) {
      await _store.take(folder.id, _urls);
    } else if (await _store.put(folder.id, _item, urls: _urls)) {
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
    if (!widget.folds) return _rows();
    if (_folders.isEmpty) {
      return ListTile(
        leading: const Icon(Icons.create_new_folder_outlined),
        title: const _Heading(),
        onTap: () => unawaited(_new()),
      );
    }
    final inside = [
      for (final folder in _folders)
        if (folder.holds(_urls)) folder.name,
    ];
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: _open,
          child: ListTile(
            leading: Icon(
              inside.isEmpty ? Icons.folder_outlined : Icons.folder_rounded,
              color: inside.isEmpty ? null : AppColors.primary,
            ),
            title: const _Heading(),
            subtitle: _open || inside.isEmpty
                ? null
                : Text(
                    inside.join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
            trailing: AnimatedRotation(
              turns: _open ? 0.5 : 0,
              duration: motion,
              child: const Icon(Icons.expand_more_rounded),
            ),
            onTap: () => setState(() => _open = !_open),
          ),
        ),
        AnimatedSize(
          duration: motion,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _open
              ? Padding(
                  padding: const EdgeInsetsDirectional.only(start: 16),
                  child: _rows(),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }

  Widget _rows() {
    final noRoom = _folders.length >= ListFolder.maxFolders;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
          if (folder.holds(_urls))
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
              hint: folder.isFull ? folderIssueText(FolderIssue.full) : null,
              onTap: folder.isFull ? null : () => unawaited(_toggle(folder)),
            ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(child: Text('my_list.folder_add'.tr())),
      const NewBadge(['list_folders']),
    ],
  );
}
