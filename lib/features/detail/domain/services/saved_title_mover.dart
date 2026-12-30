import 'dart:async';

import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/repositories/my_list_repository.dart';
import 'package:soplay/features/tracker/data/follow_service.dart';
import 'package:soplay/features/user_lists/domain/entities/user_list_kind.dart';
import 'package:soplay/features/user_lists/domain/repositories/user_lists_repository.dart';

/// Takes what is kept about a title along when the title changes its address.
///
/// A catalogue title can be saved and followed before its source is known, and
/// every list files a title under its url: without this the same title was
/// neither saved nor followed a few seconds later.
class SavedTitleMover {
  const SavedTitleMover({
    required this.myList,
    required this.private,
    required this.follows,
    required this.lists,
  });

  final MyListRepository myList;
  final PrivateListService private;
  final FollowService follows;
  final UserListsRepository lists;

  /// Done once this device has moved; the server is told behind it.
  Future<void> move(Iterable<String> from, FavoriteEntity to) async {
    for (final url in from) {
      if (url == to.contentUrl) continue;
      await private.move(url, to);
      await myList.moveFavorite(url, to);
      await follows.move(url, contentUrl: to.contentUrl, provider: to.provider);
      unawaited(_moveStatus(url, to));
    }
  }

  Future<void> _moveStatus(String url, FavoriteEntity to) async {
    for (final kind in UserListKind.values) {
      if (!lists.contains(kind, url)) continue;
      // A status set on the new address is the later word.
      if (!UserListKind.values.any((k) => lists.contains(k, to.contentUrl))) {
        await lists.add(kind, to);
      }
      await lists.remove(kind, url);
    }
  }
}
