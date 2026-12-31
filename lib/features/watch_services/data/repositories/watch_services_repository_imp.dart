import 'package:soplay/core/error/request_error_text.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/watch_services/data/datasources/watch_services_data_source.dart';
import 'package:soplay/features/watch_services/domain/entities/watch_service_entity.dart';
import 'package:soplay/features/watch_services/domain/repositories/watch_services_repository.dart';

class WatchServicesRepositoryImp implements WatchServicesRepository {
  const WatchServicesRepositoryImp(this.dataSource);

  final WatchServicesDataSource dataSource;

  @override
  Future<Result<List<WatchServiceEntity>>> loadServices({
    required String region,
  }) => _guard(() => dataSource.loadServices(region));

  static Future<Result<List<T>>> _guard<T>(
    Future<List<T>> Function() fetch,
  ) async {
    try {
      return Success(await fetch());
    } catch (e) {
      return Failure(Exception(requestErrorText(e)));
    }
  }
}
