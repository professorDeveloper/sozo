import 'package:soplay/core/error/request_error_text.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/shorts/data/datasources/shorts_remote_data_source.dart';
import 'package:soplay/features/shorts/domain/entities/short_entity.dart';
import 'package:soplay/features/shorts/domain/entities/short_like_result.dart';
import 'package:soplay/features/shorts/domain/entities/shorts_feed_result.dart';
import 'package:soplay/features/shorts/domain/repositories/shorts_repository.dart';

class ShortsRepositoryImpl implements ShortsRepository {
  const ShortsRepositoryImpl(this.dataSource);

  final ShortsRemoteDataSource dataSource;

  @override
  Future<Result<ShortsFeedResult>> getShortsFeed({
    String? cursor,
    String? query,
    int limit = 15,
  }) async {
    try {
      return Success(
        await dataSource.getShortsFeed(cursor: cursor, query: query, limit: limit),
      );
    } catch (e) {
      return Failure(Exception(requestErrorText(e)));
    }
  }

  @override
  Future<Result<ShortEntity>> getShort(String id) async {
    try {
      return Success(await dataSource.getShort(id));
    } catch (e) {
      return Failure(Exception(requestErrorText(e)));
    }
  }

  @override
  Future<Result<void>> increaseView(String id) async {
    try {
      await dataSource.increaseView(id);
      return Success<void>(null);
    } catch (e) {
      return Failure(Exception(requestErrorText(e)));
    }
  }

  @override
  Future<Result<ShortLikeResult?>> toggleLike(String id) async {
    try {
      return Success(await dataSource.toggleLike(id));
    } catch (e) {
      return Failure(
        Exception(
          requestErrorText(e, byStatus: const {401: 'shorts.sign_in_to_like'}),
        ),
      );
    }
  }
}
