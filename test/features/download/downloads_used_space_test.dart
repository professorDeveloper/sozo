import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/download/domain/entities/download_location.dart';
import 'package:soplay/features/download/domain/entities/download_status.dart';
import 'package:soplay/features/download/domain/entities/storage_usage.dart';
import 'package:soplay/features/download/domain/usecases/control_download_usecase.dart';
import 'package:soplay/features/download/domain/usecases/download_location_usecase.dart';
import 'package:soplay/features/download/domain/usecases/download_storage_usecase.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';
import 'package:soplay/features/download/domain/usecases/remove_download_usecase.dart';
import 'package:soplay/features/download/domain/usecases/verify_downloads_usecase.dart';
import 'package:soplay/features/download/presentation/bloc/downloads_bloc.dart';

import 'offline_fakes.dart';

class _Downloads extends MemoryDownloads {
  int measured = 0;

  @override
  bool get isWaitingForWifi => false;

  @override
  Future<StorageUsage> usage() async {
    measured++;
    final done = rows.values.where((d) => d.status.isPlayable).length;
    return StorageUsage(usedBytes: done * 100, freeBytes: 1, itemCount: 1);
  }
}

class _Verify implements VerifyDownloadsUseCase {
  @override
  dynamic noSuchMethod(Invocation i) => Future<int>.value(0);
}

class _Locations implements DownloadLocationUseCase {
  @override
  Future<List<DownloadLocation>> call() async => const [];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Hive implements HiveService {
  @override
  bool get downloadWifiOnly => false;
  @override
  int get downloadCooldownSeconds => 0;
  @override
  String getDownloadLocation() => '';
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('the used space follows a download that finishes, and is not worked '
      'out again while one runs', () async {
    final all = _Downloads()
      ..put(episode(1))
      ..put(episode(2, status: DownloadStatus.downloading));
    final bloc = DownloadsBloc(
      getDownloads: GetDownloadsUseCase(all),
      control: ControlDownloadUseCase(all),
      remove: RemoveDownloadUseCase(all),
      verify: _Verify(),
      storage: DownloadStorageUseCase(all),
      location: _Locations(),
      hive: _Hive(),
    )..add(const DownloadsStarted());
    await bloc.stream.firstWhere((s) => s.usage.usedBytes == 100);

    for (var i = 0; i < 5; i++) {
      all.put(episode(2, status: DownloadStatus.downloading));
      await pumpEventQueue();
    }
    expect(all.measured, 1);

    all.put(episode(2));
    await bloc.stream.firstWhere((s) => s.usage.usedBytes == 200);
    expect(all.measured, 2);
  });
}
