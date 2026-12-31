import 'dart:async';

import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/my_list/data/datasources/list_folder_store.dart';
import 'package:soplay/features/my_list/data/datasources/list_folders_remote_data_source.dart';
import 'package:soplay/features/my_list/domain/entities/list_folder.dart';

/// Keeps the active profile's folders on the account.
///
/// Folders are made and changed on the device first and work without any of
/// this. A failure is nobody's concern: what is unsent goes with the next
/// change, when the network is back, or at the next start.
class ListFolderSync {
  ListFolderSync({
    required this.remote,
    required this.store,
    required this.account,
    Stream<void>? reconnects,
  }) {
    store.onEdited = () => unawaited(sync());
    reconnects?.listen((_) {
      if (account() != null && store.pending().isNotEmpty) unawaited(sync());
    });
  }

  final ListFoldersRemoteDataSource remote;
  final ListFolderStore store;

  /// Who is signed in, or null.
  final String? Function() account;

  static const int _batchItems = 2000;
  static const int _batchFolders = 50;

  /// Not asked again in this run of the app.
  bool _notDeployed = false;

  Future<void>? _running;
  bool _again = false;

  Future<void> sync() {
    if (_notDeployed || account() == null) return Future.value();
    _again = true;
    return _running ??= _run().whenComplete(() => _running = null);
  }

  Future<void> _run() async {
    try {
      while (_again && account() != null) {
        _again = false;
        await _pass();
      }
    } on ListFoldersNotDeployed {
      _notDeployed = true;
    } catch (_) {
      _again = false;
    }
  }

  Future<void> _pass() async {
    final whose = (account(), ProfileScope.namespace);
    final tried = <String, int>{};
    var asked = false;
    while (true) {
      final due = _batch(
        store.pending().where((f) => tried[f.id] != f.updatedAt),
      );
      if (due.isEmpty && asked) return;
      final sent = {for (final folder in due) folder.id: folder.updatedAt};
      tried.addAll(sent);
      final answer = due.isEmpty
          ? await remote.getAll()
          : await remote.save(due);
      asked = true;
      // Signed out, or another profile, while this was on its way.
      if (whose != (account(), ProfileScope.namespace)) return;
      await store.adopt(answer, sent: sent);
    }
  }

  static List<ListFolder> _batch(Iterable<ListFolder> due) {
    final out = <ListFolder>[];
    var items = 0;
    for (final folder in due.take(_batchFolders)) {
      items += folder.items.length;
      if (out.isNotEmpty && items > _batchItems) break;
      out.add(folder);
    }
    return out;
  }
}
