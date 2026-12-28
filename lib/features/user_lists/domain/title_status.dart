import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/domain/continue_watching.dart';
import 'package:soplay/features/user_lists/domain/entities/user_list_kind.dart';

/// Where each title stands: what the viewer said, or, for a title they said
/// nothing about, what their history says.
class TitleStatuses {
  TitleStatuses({
    required Map<UserListKind, Set<String>> chosen,
    required Iterable<HistoryItem> history,
  }) : _chosen = chosen {
    for (final item in history) {
      final seen = _latest[item.contentUrl];
      if (seen == null || item.watchedAt > seen.watchedAt) {
        _latest[item.contentUrl] = item;
      }
    }
  }

  final Map<UserListKind, Set<String>> _chosen;
  final Map<String, HistoryItem> _latest = {};

  bool isIn(UserListKind kind, String url) =>
      (_chosen[kind]?.contains(url) ?? false) || _automatic(url) == kind;

  UserListKind? _automatic(String url) {
    if (_chosen.values.any((urls) => urls.contains(url))) return null;
    final item = _latest[url];
    if (item == null) return null;
    final done = isOver(item) && (!item.isSerial || item.isFinale);
    return done ? UserListKind.watched : UserListKind.watching;
  }
}
