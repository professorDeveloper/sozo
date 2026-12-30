import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';

abstract class MyListRepository {
  Future<Result<List<FavoriteEntity>>> getFavorites();
  Future<Result<void>> addFavorite(FavoriteEntity entity);
  Future<Result<void>> removeFavorite(String contentUrl);

  /// Files the title saved under [fromUrl] as [to], with the date it had.
  /// Nothing happens when it is not saved. Done once this device has moved.
  Future<void> moveFavorite(String fromUrl, FavoriteEntity to);
  Future<void> syncAfterLogin();
}
