import 'package:soplay/core/error/request_error_text.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/reports/data/datasources/reports_data_source.dart';
import 'package:soplay/features/reports/domain/entities/report_payload.dart';
import 'package:soplay/features/reports/domain/repositories/reports_repository.dart';

class ReportsRepositoryImpl implements ReportsRepository {
  final ReportsDataSource dataSource;
  const ReportsRepositoryImpl(this.dataSource);

  @override
  Future<Result<void>> submit(ReportPayload payload) async {
    try {
      await dataSource.submit(payload);
      return const Success(null);
    } catch (e) {
      return Failure(
        Exception(
          requestErrorText(
            e,
            byStatus: const {
              403: 'reports.error_new_account',
              409: 'reports.error_already',
              429: 'reports.error_limit',
            },
          ),
        ),
      );
    }
  }
}
