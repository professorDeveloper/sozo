import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/error/request_error_text.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/banners/data/datasources/banners_data_source.dart';
import 'package:soplay/features/banners/domain/entities/banner_item.dart';
import 'package:soplay/features/banners/domain/repositories/banners_repository.dart';

class BannersRepositoryImpl implements BannersRepository {
  final BannersDataSource dataSource;
  final Edition edition;

  const BannersRepositoryImpl(this.dataSource, {this.edition = Edition.app});

  @override
  Future<Result<List<BannerItem>>> list(String placement) async {
    if (edition.store) return const Success([]);
    try {
      final items = await dataSource.list(placement);
      return Success(items);
    } catch (e) {
      return Failure(Exception(requestErrorText(e)));
    }
  }

  @override
  Future<void> trackView(String id) async {
    try {
      await dataSource.view(id);
    } catch (_) {}
  }

  @override
  Future<void> trackClick(String id) async {
    try {
      await dataSource.click(id);
    } catch (_) {}
  }
}
