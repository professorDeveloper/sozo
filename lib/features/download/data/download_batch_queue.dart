import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/download/domain/entities/download_request.dart';
import 'package:soplay/features/download/domain/entities/download_status.dart';
import 'package:soplay/features/download/domain/repositories/download_repository.dart';
import 'package:soplay/features/download/domain/usecases/download_request_builder.dart';
import 'package:soplay/features/download/domain/usecases/enqueue_download_usecase.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';

/// An episode or chapter picked for a batch, with its place in the whole run,
/// which is what the offline reader orders chapters by.
typedef BatchEntry = ({EpisodeEntity episode, int place});

/// How far a batch has got.
class BatchProgress {
  const BatchProgress({
    required this.total,
    this.added = 0,
    this.present = 0,
    this.failed = 0,
    this.noSpace = false,
  });

  final int total;
  final int added;

  /// In downloads already.
  final int present;
  final int failed;

  /// The device was full, and nothing after that was tried.
  final bool noSpace;

  int get done => added + present + failed;

  BatchProgress operator +(BatchProgress other) => BatchProgress(
    total: total + other.total,
    added: added + other.added,
    present: present + other.present,
    failed: failed + other.failed,
    noSpace: noSpace || other.noSpace,
  );
}

class _Batch {
  _Batch(this.title, this.entries, {required this.reader})
    : progress = BatchProgress(total: entries.length);

  final DownloadTitle title;
  final List<BatchEntry> entries;
  final bool reader;
  final Completer<BatchProgress> finished = Completer<BatchProgress>();
  BatchProgress progress;
  bool stopped = false;
}

/// Prepares the episodes picked on a title's list for download, one at a time:
/// each needs a resolve of its own, and thirty at once get a provider to refuse
/// all thirty.
///
/// Outlives the page they were picked on, and works from its own copy of them:
/// sorting or leaving that page changes nothing here.
class DownloadBatchQueue {
  DownloadBatchQueue({
    required DownloadRequestBuilder builder,
    required EnqueueDownloadUseCase enqueue,
    required GetDownloadsUseCase downloads,
  }) : _builder = builder,
       _enqueue = enqueue,
       _downloads = downloads;

  final DownloadRequestBuilder _builder;
  final EnqueueDownloadUseCase _enqueue;
  final GetDownloadsUseCase _downloads;

  final List<_Batch> _batches = [];
  final ValueNotifier<int> _revision = ValueNotifier(0);
  AppLifecycleListener? _lifecycle;
  int _pauses = 0;

  /// Ticks whenever [progressOf] may have changed.
  ValueListenable<int> get revision => _revision;

  /// Everything being prepared for one title, or null when nothing is.
  BatchProgress? progressOf(String contentUrl) {
    BatchProgress? sum;
    for (final b in _batches) {
      if (b.stopped || b.title.contentUrl != contentUrl) continue;
      sum = sum == null ? b.progress : sum + b.progress;
    }
    return sum;
  }

  /// Queues [entries] behind whatever is being prepared. Completes when they
  /// have all been tried, or when [stop] was called.
  Future<BatchProgress> add(
    DownloadTitle title,
    Iterable<BatchEntry> entries, {
    required bool reader,
  }) {
    final batch = _Batch(title, List.of(entries), reader: reader);
    _batches.add(batch);
    if (_lifecycle == null) unawaited(_run());
    _revision.value++;
    return batch.finished.future;
  }

  /// Prepares nothing more for this title. What was added stays.
  void stop(String contentUrl) {
    for (final b in _batches) {
      if (b.title.contentUrl == contentUrl) b.stopped = true;
    }
    _revision.value++;
  }

  Future<void> _run() async {
    _lifecycle = AppLifecycleListener(onPause: () => _pauses++);
    while (_batches.isNotEmpty) {
      final batch = _batches.first;
      for (final entry in batch.entries) {
        if (batch.stopped || batch.progress.noSpace) break;
        await _prepare(batch, entry);
        _revision.value++;
      }
      _batches.removeAt(0);
      _revision.value++;
      batch.finished.complete(batch.progress);
    }
    _lifecycle?.dispose();
    _lifecycle = null;
  }

  Future<void> _prepare(_Batch batch, BatchEntry entry) async {
    EnqueueOutcome? outcome;
    try {
      if (_isHere(batch, entry)) {
        outcome = EnqueueOutcome.alreadyPresent;
      } else {
        final pauses = _pauses;
        var request = (await _build(batch, entry)).request;
        // iOS cuts the connections of a suspended app: that says nothing about
        // the episode.
        if (request == null && pauses != _pauses && !batch.stopped) {
          request = (await _build(batch, entry)).request;
        }
        if (batch.stopped) return;
        if (request != null) outcome = await _enqueue(request);
      }
    } catch (e) {
      debugPrint('[batch] ${entry.episode.numberLabel}: $e');
    }
    final now = batch.progress;
    batch.progress =
        now +
        switch (outcome) {
          EnqueueOutcome.started => const BatchProgress(total: 0, added: 1),
          EnqueueOutcome.alreadyPresent => const BatchProgress(
            total: 0,
            present: 1,
          ),
          EnqueueOutcome.noSpace => BatchProgress(
            total: 0,
            failed: now.total - now.done,
            noSpace: true,
          ),
          _ => const BatchProgress(total: 0, failed: 1),
        };
  }

  Future<DownloadBuild> _build(_Batch batch, BatchEntry entry) => batch.reader
      ? _builder.chapter(batch.title, entry.episode, chapterIndex: entry.place)
      : _builder.quietVideo(batch.title, entry.episode);

  /// Spares listing the pages of a chapter that is on the device. An episode
  /// is always asked for: queueing it again saves subtitles it was missing.
  bool _isHere(_Batch batch, BatchEntry entry) {
    if (!batch.reader) return false;
    final item = _downloads.byId(
      DownloadRequest.mangaChapterId(
        contentUrl: batch.title.contentUrl,
        provider: batch.title.provider,
        chapterRef: entry.episode.mediaRef,
      ),
    );
    if (item == null) return false;
    return item.status.isActive ||
        item.status == DownloadStatus.completed &&
            _downloads.pathOf(item) != null;
  }
}
