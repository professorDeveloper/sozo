import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/usecases/add_favorite_usecase.dart';
import 'package:soplay/features/my_list/domain/usecases/remove_favorite_usecase.dart';
import 'package:soplay/features/tracker/data/follow_service.dart';
import 'package:soplay/features/user_lists/domain/entities/user_list_kind.dart';
import 'package:soplay/features/user_lists/domain/repositories/user_lists_repository.dart';

/// Takes a title into the private list, and out of it again.
class PrivateMover {
  const PrivateMover({
    required this.private,
    required this.addFavorite,
    required this.removeFavorite,
    required this.history,
    required this.follows,
    required this.lists,
  });

  final PrivateListService private;
  final AddFavoriteUseCase addFavorite;
  final RemoveFavoriteUseCase removeFavorite;
  final HistoryService history;
  final FollowService follows;
  final UserListsRepository lists;

  /// Files [title] as private and takes everything else kept under [urls]
  /// away, here and in the account. True when that included a follow or a
  /// status, which the viewer has to be told of.
  Future<bool> moveIn(FavoriteEntity title, Set<String> urls) async {
    await private.add(title, aliases: urls);
    var more = false;
    for (final url in urls) {
      await removeFavorite(url);
      await history.removeByContentUrl(url);
      if (follows.isFollowed(url)) {
        more = true;
        await follows.unfollow(url);
      }
      for (final kind in UserListKind.values) {
        if (!lists.contains(kind, url)) continue;
        more = true;
        await lists.remove(kind, url);
      }
    }
    return more;
  }

  Future<void> moveOut(FavoriteEntity title, Set<String> urls) async {
    for (final url in urls) {
      await private.remove(url);
    }
    await addFavorite(title);
  }
}
