// The queue behind "download these": what it asks for, in what order, and what
// it says became of them.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/download/data/download_batch_queue.dart';
import 'package:soplay/features/download/domain/entities/download_request.dart';
import 'package:soplay/features/download/domain/repositories/download_repository.dart';
import 'package:soplay/features/download/domain/usecases/download_request_builder.dart';
import 'package:soplay/features/download/domain/usecases/enqueue_download_usecase.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';

import 'offline_fakes.dart';

const _show = DownloadTitle(
  contentUrl: 'https://old.test/show',
  provider: 'old',
  title: 'Show',
);
const _manga = DownloadTitle(
  contentUrl: 'https://old.test/manga',
  provider: 'mn:old',
  title: 'Manga',
);

class _Builder implements DownloadRequestBuilder {
  final List<int> asked = [];
  final List<int?> places = [];
  final Set<int> broken = {};
  final Set<int> brokenOnce = {};
  int running = 0;
  int most = 0;
  Completer<void>? held;

  /// Runs once, while the next episode is being prepared.
  void Function()? during;

  Future<DownloadBuild> _answer(DownloadTitle title, EpisodeEntity e) async {
    asked.add(e.episode);
    running++;
    if (running > most) most = running;
    final hook = during;
    during = null;
    hook?.call();
    await held?.future;
    running--;
    if (e.label == 'throws') throw StateError('no');
    if (brokenOnce.remove(e.episode) || broken.contains(e.episode)) {
      return const DownloadBuild.failed(DownloadBuildFailure.resolveFailed);
    }
    return DownloadBuild.ready(
      DownloadRequest.video(
        contentUrl: title.contentUrl,
        provider: title.provider,
        title: title.title,
        sourceUrl: 'https://cdn.test/${e.episode}.mp4',
        episodeNumber: e.episode,
      ),
    );
  }

  @override
  Future<DownloadBuild> quietVideo(DownloadTitle title, EpisodeEntity ep) =>
      _answer(title, ep);

  @override
  Future<DownloadBuild> chapter(
    DownloadTitle title,
    EpisodeEntity ch, {
    int? chapterIndex,
  }) {
    places.add(chapterIndex);
    return _answer(title, ch);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Enqueue implements EnqueueDownloadUseCase {
  final List<int?> added = [];
  final Map<int, EnqueueOutcome> answers = {};

  @override
  Future<EnqueueOutcome> call(DownloadRequest request) async {
    final outcome = answers[request.episodeNumber] ?? EnqueueOutcome.started;
    if (outcome == EnqueueOutcome.started) added.add(request.episodeNumber);
    return outcome;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

List<BatchEntry> _entries(Iterable<int> numbers) => [
  for (final n in numbers)
    (
      episode: EpisodeEntity(
        episode: n,
        label: 'Episode $n',
        mediaRef: '/old/ch$n',
      ),
      place: n - 1,
    ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Builder builder;
  late _Enqueue enqueue;
  late MemoryDownloads downloads;
  late DownloadBatchQueue queue;

  setUp(() {
    builder = _Builder();
    enqueue = _Enqueue();
    downloads = MemoryDownloads();
    queue = DownloadBatchQueue(
      builder: builder,
      enqueue: enqueue,
      downloads: GetDownloadsUseCase(downloads),
    );
  });

  test('takes the list once, and prepares one at a time', () async {
    final picked = _entries([1, 2, 3]);
    final done = queue.add(_show, picked, reader: false);
    picked
      ..clear()
      ..addAll(_entries([24, 23, 22]));
    final result = await done;
    expect(enqueue.added, [1, 2, 3]);
    expect(builder.most, 1);
    expect((result.added, result.total), (3, 3));
    expect(queue.progressOf(_show.contentUrl), isNull);
  });

  test('tells added, present and failed apart', () async {
    builder.broken.add(2);
    enqueue.answers[3] = EnqueueOutcome.alreadyPresent;
    enqueue.answers[4] = EnqueueOutcome.notDownloadable;
    final seen = <int>[];
    queue.revision.addListener(() {
      final now = queue.progressOf(_show.contentUrl);
      if (now != null) seen.add(now.done);
    });
    final result = await queue.add(_show, [
      ..._entries([1, 2, 3, 4]),
      (
        episode: const EpisodeEntity(episode: 5, label: 'throws', mediaRef: ''),
        place: 4,
      ),
      ..._entries([6]),
    ], reader: false);
    expect((result.added, result.present, result.failed), (2, 1, 3));
    expect(seen.toSet(), {0, 1, 2, 3, 4, 5, 6});
  });

  test('a full device ends it, and the rest count as failed', () async {
    enqueue.answers[2] = EnqueueOutcome.noSpace;
    final result = await queue.add(
      _show,
      _entries([1, 2, 3, 4, 5]),
      reader: false,
    );
    expect(builder.asked, [1, 2]);
    expect((result.added, result.failed, result.noSpace), (1, 4, true));
  });

  test('a second title waits its turn, and both are told apart', () async {
    final hold = builder.held = Completer<void>();
    final first = queue.add(_show, _entries([1, 2]), reader: false);
    final second = queue.add(_manga, _entries([7]), reader: true);
    expect(queue.progressOf(_show.contentUrl)!.total, 2);
    expect(queue.progressOf(_manga.contentUrl)!.done, 0);
    expect(builder.asked, [1]);
    hold.complete();
    expect((await first).added, 2);
    expect((await second).added, 1);
    expect(builder.asked, [1, 2, 7]);
    expect(builder.places, [6]);
  });

  test('stops where it is, and keeps what was added', () async {
    final done = queue.add(_show, _entries([1, 2, 3, 4]), reader: false);
    queue.revision.addListener(() {
      if (queue.progressOf(_show.contentUrl)?.done == 2) {
        queue.stop(_show.contentUrl);
      }
    });
    final result = await done;
    expect(enqueue.added, [1, 2]);
    expect((result.added, result.failed), (2, 0));

    expect(
      (await queue.add(_show, _entries([9]), reader: false)).added,
      1,
      reason: 'stopping one batch does not stop the next',
    );
  });

  test('asks again for the one the app was suspended on', () async {
    builder.brokenOnce.addAll([1, 2]);
    builder.during = () {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
          state,
        );
      }
    };
    final result = await queue.add(_show, _entries([1, 2]), reader: false);
    expect(builder.asked, [1, 1, 2]);
    expect((result.added, result.failed), (1, 1));
  });

  test('a chapter that is on the device is not asked for', () async {
    downloads.put(chapter(1));
    downloads.put(chapter(2));
    downloads.paths[chapter(1).id] = '/there';
    final result = await queue.add(_manga, _entries([1, 2]), reader: true);
    expect(builder.asked, [2], reason: 'the files of chapter 2 are gone');
    expect((result.added, result.present), (1, 1));
  });
}
