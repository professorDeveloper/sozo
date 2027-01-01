// What the Download button of a film says about the download it started.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/features/detail/presentation/widgets/film_download_action.dart';
import 'package:soplay/features/download/domain/entities/download_item.dart';
import 'package:soplay/features/download/domain/entities/download_request.dart';
import 'package:soplay/features/download/domain/entities/download_status.dart';
import 'package:soplay/features/download/domain/repositories/download_repository.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';

const _url = 'https://src.test/film';

class _Downloads implements DownloadRepository {
  @override
  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  DownloadStatus? status;
  bool onDisk = true;
  String detail = '';

  void become(DownloadStatus? next) {
    status = next;
    revision.value++;
  }

  @override
  DownloadItem? byId(String id) => status == null
      ? null
      : DownloadItem(
          id: DownloadRequest.videoId(contentUrl: _url),
          contentUrl: _url,
          provider: 'src',
          title: 'Film',
          sourceUrl: '$_url.mp4',
          relativePath: 'film.mp4',
          createdAt: 1,
          status: status!,
          completedUnits: 40,
          totalUnits: 100,
          failureDetail: detail,
        );

  @override
  String? absolutePathOf(DownloadItem item) => onDisk ? '/film.mp4' : null;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late _Downloads downloads;
  late int asked;

  setUp(() async {
    await getIt.reset();
    downloads = _Downloads();
    asked = 0;
    getIt.registerSingleton<GetDownloadsUseCase>(
      GetDownloadsUseCase(downloads),
    );
  });
  tearDown(getIt.reset);

  Future<void> show(WidgetTester tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: Row(
              children: [
                FilmDownloadAction(
                  contentUrl: _url,
                  onDownload: () => asked++,
                ),
              ],
            ),
          ),
        ),
        GoRoute(
          path: '/downloads',
          builder: (_, state) => Scaffold(
            body: Text(
              state.uri.query.isEmpty ? 'all downloads' : state.uri.query,
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump();
  }

  testWidgets('follows the download it started, and then opens it', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(find.text('detail.download_action'));
    expect(asked, 1);

    downloads.become(DownloadStatus.pending);
    await tester.pump();
    expect(find.text('downloads.pending'), findsOneWidget);

    downloads.become(DownloadStatus.downloading);
    await tester.pump();
    expect(find.text('downloads.downloading'), findsOneWidget);
    final ring = tester.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(ring.value, closeTo(0.4, 0.001));

    downloads.become(DownloadStatus.paused);
    await tester.pump();
    expect(find.text('downloads.paused'), findsOneWidget);

    downloads.become(DownloadStatus.completed);
    await tester.pump();
    await tester.tap(find.text('downloads.downloaded'));
    await tester.pumpAndSettle();
    expect(find.text('all downloads'), findsOneWidget);
    expect(asked, 1);
  });

  testWidgets('a failed one opens the queue', (tester) async {
    downloads.status = DownloadStatus.failed;
    await show(tester);
    await tester.tap(find.text('downloads.failed'));
    await tester.pumpAndSettle();
    expect(find.text('view=files'), findsOneWidget);
  });

  testWidgets('a cancelled one is offered again, not called failed', (
    tester,
  ) async {
    downloads
      ..status = DownloadStatus.failed
      ..detail = DownloadItem.cancelledDetail;
    await show(tester);
    expect(find.text('downloads.failed'), findsNothing);
    await tester.tap(find.text('detail.download_action'));
    expect(asked, 1);
  });

  testWidgets('a finished one whose file is gone can be fetched again', (
    tester,
  ) async {
    downloads
      ..onDisk = false
      ..status = DownloadStatus.completed;
    await show(tester);
    await tester.tap(find.text('detail.download_action'));
    expect(asked, 1);
  });
}
