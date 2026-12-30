import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data' show BytesBuilder;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'package:soplay/core/player/hls_variants.dart';
import 'package:soplay/core/network/http_headers.dart';
import 'package:soplay/core/network/web_page_sniff.dart';
import 'package:soplay/features/download/data/datasources/download_background_session.dart';
import 'package:soplay/features/download/domain/download_layout.dart';
import 'package:soplay/features/download/domain/entities/download_failure.dart';
import 'package:soplay/features/download/domain/entities/download_kind.dart';

/// A slice of a larger file, as an HLS `#EXT-X-BYTERANGE` names it.
typedef HlsByteRange = ({int offset, int length});

/// A step forward, reported to whoever is driving the transfer.
class TransferProgress {
  const TransferProgress({
    required this.completedUnits,
    required this.totalUnits,
    required this.sizeBytes,
  });

  final int completedUnits;
  final int totalUnits;
  final int sizeBytes;
}

/// What a transfer produced.
class TransferResult {
  const TransferResult.success({
    required this.artefactPath,
    required this.completedUnits,
    required this.totalUnits,
    required this.sizeBytes,
  }) : failure = null,
       detail = '',
       left = null;

  const TransferResult.failed(this.failure, this.detail)
    : artefactPath = '',
      completedUnits = 0,
      totalUnits = 0,
      sizeBytes = 0,
      left = null;

  /// Stopped because the app is leaving, with [left] still to fetch.
  /// [sizeBytes] is the whole size of a single file, when the server said.
  const TransferResult.stopped(
    List<BackgroundFile> this.left, {
    this.sizeBytes = 0,
  }) : artefactPath = '',
       completedUnits = 0,
       totalUnits = 0,
       failure = null,
       detail = '';

  /// Absolute path of what was written. Empty on failure.
  final String artefactPath;
  final int completedUnits;
  final int totalUnits;
  final int sizeBytes;
  final DownloadFailureKind? failure;
  final String detail;

  /// What the system has to fetch for this transfer to be whole. Null unless
  /// the transfer was asked to leave.
  final List<BackgroundFile>? left;

  bool get ok => failure == null && left == null;
}

/// Thrown internally when a response is not the media it claimed to be.
class _NotMediaException implements Exception {
  const _NotMediaException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The in-process downloader: iOS, macOS, Windows, Linux.
///
/// Android does not use this — its transfers run in a foreground service so
/// they survive the app being backgrounded — but the two agree on the layout
/// on disk, byte for byte, so a download made by either is readable by the
/// other. That matters more than it sounds: the verifier is shared, and a
/// verifier that only understood one engine's output would condemn the other's
/// downloads as broken.
///
/// ## What is different from the code this replaces
///
/// * Nothing is written to its final name until it is finished. A killed
///   process used to leave a partial `video.mp4` that looked complete.
/// * Every multi-part download writes a manifest, so "is this whole" can be
///   answered later rather than assumed.
/// * A response that is not media is a failure with a name, instead of an
///   HTML error page saved under a video's extension.
class DownloadTransferDataSource {
  DownloadTransferDataSource({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(minutes: 5),
              followRedirects: true,
              maxRedirects: 5,
              validateStatus: (s) => s != null && s < 400,
            ),
          );

  final Dio _dio;

  /// One failed segment out of a thousand should not cost the episode.
  static const int _segmentAttempts = 3;

  /// Segments in flight at once. One at a time left most of a connection idle
  /// — each segment is a few hundred KB, so the round trip, not the bandwidth,
  /// set the pace — and a 24-minute episode took as long to save as to watch.
  /// Four keeps a CDN busy without looking like a crawler.
  static const int _segmentWorkers = 4;

  /// Pages and chapter pictures in flight at once. Image hosts are smaller and
  /// quicker to rate-limit than video CDNs.
  static const int _pageWorkers = 3;

  /// A single file whose connection drops midway picks up from the bytes it
  /// has, this many times, before the download is called failed.
  static const int _fileResumes = 3;

  /// A single file goes to the system in pieces, so that the finished ones
  /// count when the app is back before the end. Few enough of them to be
  /// queued at once.
  static const int _pieceBytes = 16 * 1024 * 1024;
  static const int _maxPieces = 200;

  final Map<String, _Run> _runs = {};

  /// Asks transfer [id] to stop and answer with what it has left, as soon as
  /// it knows. A file that would have to be fetched again from its start is
  /// given up only on the [lastCall].
  void leave(String id, {bool lastCall = false}) =>
      _runs[id]?.leave(lastCall: lastCall);

  /// Takes [leave] back for the transfers that have not stopped yet.
  void stay() {
    for (final run in _runs.values) {
      run.stay();
    }
  }

  /// [leaving] starts a transfer only to find out what it consists of: it
  /// stops as [leave] would stop it. [offline] puts together what is already
  /// on disk and never opens a connection.
  Future<TransferResult> run({
    required String id,
    required String dirPath,
    required DownloadKind kind,
    required String sourceUrl,
    int? videoHeight,
    required Map<String, String> headers,
    required List<String> pageUrls,
    String? chapterHtml,
    List<Map<String, String>> imageHeaders = const [],
    required CancelToken cancel,
    required void Function(TransferProgress) onProgress,
    bool leaving = false,
    bool offline = false,
  }) async {
    final run = _runs[id] = _Run(
      leaving: leaving,
      stays: [sourceUrl, ...pageUrls].any(_servedByApp),
    );
    unawaited(cancel.whenCancel.then((_) => run.cancel()));
    try {
      final away = await _adopt(
        run: run,
        dirPath: dirPath,
        kind: kind,
        url: sourceUrl,
        onProgress: onProgress,
      );
      if (away?.whole ?? false) {
        run.stay();
      } else if (offline) {
        return const TransferResult.stopped([]);
      }
      final result = await _fetch(
        run: run,
        away: away,
        dirPath: dirPath,
        kind: kind,
        sourceUrl: sourceUrl,
        videoHeight: videoHeight,
        headers: headers,
        pageUrls: pageUrls,
        chapterHtml: chapterHtml,
        imageHeaders: imageHeaders,
        cancel: run.stop,
        onProgress: onProgress,
      );
      if (result.ok) {
        if (away != null) await _awayRecord(dirPath).delete();
        return result;
      }
      if (!run.isLeaving || cancel.isCancelled) return result;
      final files = await run.left!();
      await _writeAway(dirPath, url: sourceUrl, run: run, files: files);
      return TransferResult.stopped(files, sizeBytes: run.size);
    } on FileSystemException catch (e) {
      final detail = '${e.message} ${e.osError?.message ?? ''}'.trim();
      return TransferResult.failed(
        DownloadFailureKind.classify(detail),
        detail,
      );
    } finally {
      if (identical(_runs[id], run)) _runs.remove(id);
    }
  }

  Future<TransferResult> _fetch({
    required _Run run,
    required _Away? away,
    required String dirPath,
    required DownloadKind kind,
    required String sourceUrl,
    int? videoHeight,
    required Map<String, String> headers,
    required List<String> pageUrls,
    String? chapterHtml,
    List<Map<String, String>> imageHeaders = const [],
    required CancelToken cancel,
    required void Function(TransferProgress) onProgress,
  }) async {
    try {
      await Directory(dirPath).create(recursive: true);
      return switch (kind) {
        DownloadKind.video => await _direct(
          run: run,
          away: away,
          dirPath: dirPath,
          url: sourceUrl,
          headers: headers,
          cancel: cancel,
          onProgress: onProgress,
        ),
        DownloadKind.hls => await _hls(
          run: run,
          away: away,
          videoHeight: videoHeight,
          dirPath: dirPath,
          url: sourceUrl,
          headers: headers,
          cancel: cancel,
          onProgress: onProgress,
        ),
        // One kind, two shapes. A comic chapter is a folder of images; a
        // novel chapter is one document, whose pictures are fetched into the
        // same folder so the words and the illustrations are deleted together.
        DownloadKind.manga =>
          (chapterHtml ?? '').trim().isNotEmpty
              ? await _prose(
                  dirPath: dirPath,
                  html: chapterHtml!,
                  sourceUrl: sourceUrl,
                  headers: headers,
                  cancel: cancel,
                  onProgress: onProgress,
                )
              : await _pages(
                  run: run,
                  dirPath: dirPath,
                  pageUrls: pageUrls,
                  imageHeaders: imageHeaders,
                  headers: headers,
                  cancel: cancel,
                  onProgress: onProgress,
                ),
      };
    } on _NotMediaException catch (e) {
      return TransferResult.failed(DownloadFailureKind.notMedia, e.message);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        return const TransferResult.failed(
          DownloadFailureKind.unknown,
          'cancelled',
        );
      }
      final status = e.response?.statusCode;
      final detail = status == null ? (e.message ?? '$e') : 'HTTP $status';
      return TransferResult.failed(
        DownloadFailureKind.classify(detail),
        detail,
      );
    } on FileSystemException catch (e) {
      // `ENOSPC` arrives here rather than from the network layer, and it is the
      // one failure where retrying without doing anything else is pointless.
      final detail = '${e.message} ${e.osError?.message ?? ''}'.trim();
      return TransferResult.failed(
        DownloadFailureKind.classify(detail),
        detail,
      );
    } catch (e) {
      return TransferResult.failed(DownloadFailureKind.classify('$e'), '$e');
    }
  }

  // --- one file ------------------------------------------------------------

  Future<TransferResult> _direct({
    required _Run run,
    required _Away? away,
    required String dirPath,
    required String url,
    required Map<String, String> headers,
    required CancelToken cancel,
    required void Function(TransferProgress) onProgress,
  }) async {
    final target = _videoFile(dirPath, url);
    final part = File(DownloadLayout.partOf(target.path));

    var written = 0;
    var total = away?.total ?? 0;
    // A dropped connection used to fail the whole file and wait out the
    // queue's retry backoff before a new request resumed it. It resumes here,
    // at once, from the bytes already on disk.
    for (var round = 0; ; round++) {
      try {
        final got = await _directOnce(
          run: run,
          url: url,
          part: part,
          headers: headers,
          cancel: cancel,
          knownTotal: total,
          onProgress: onProgress,
        );
        written = got.written;
        total = got.total;
        if (cancel.isCancelled) {
          return const TransferResult.failed(
            DownloadFailureKind.unknown,
            'cancelled',
          );
        }
        if (total > 0 && written < total && round < _fileResumes) continue;
        break;
      } on DioException catch (e) {
        if (CancelToken.isCancel(e) ||
            !_resumable(e) ||
            round >= _fileResumes) {
          rethrow;
        }
        await Future<void>.delayed(Duration(milliseconds: 800 * (round + 1)));
      } on FileSystemException {
        rethrow;
      } on _NotMediaException {
        rethrow;
      } on SocketException {
        if (round >= _fileResumes) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 800 * (round + 1)));
      } on HttpException {
        if (round >= _fileResumes) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 800 * (round + 1)));
      }
    }

    if (written <= 0) {
      return const TransferResult.failed(
        DownloadFailureKind.incomplete,
        'nothing was written',
      );
    }
    // The server stated a length and we have less than it: the connection
    // dropped clean, which looks exactly like success from here.
    if (total > 0 && written < total) {
      return TransferResult.failed(
        DownloadFailureKind.incomplete,
        'truncated at $written of $total bytes',
      );
    }

    if (await target.exists()) await target.delete();
    await part.rename(target.path);

    return TransferResult.success(
      artefactPath: target.path,
      completedUnits: written,
      totalUnits: written,
      sizeBytes: written,
    );
  }

  /// One request for the rest of [part]: from the bytes it already holds, or
  /// from the start when the server will not serve a range.
  Future<({int written, int total})> _directOnce({
    required _Run run,
    required String url,
    required File part,
    required Map<String, String> headers,
    required CancelToken cancel,
    required int knownTotal,
    required void Function(TransferProgress) onProgress,
  }) async {
    final existing = await part.exists() ? await part.length() : 0;
    if (knownTotal > 0 && existing >= knownTotal) {
      return (written: existing, total: knownTotal);
    }

    final response = await _dio.get<ResponseBody>(
      url,
      cancelToken: cancel,
      options: Options(
        headers: {...headers, if (existing > 0) 'Range': 'bytes=$existing-'},
        responseType: ResponseType.stream,
      ),
    );

    // Checked before the partial is touched: a web page now must not cost the
    // bytes an earlier attempt already saved.
    final body = await _mediaBody(
      response.data!.stream,
      response.headers.value('content-type'),
    );

    // 206 means the server honoured the range; anything else means starting
    // over, and appending to the old bytes would corrupt the file silently.
    final append = existing > 0 && response.statusCode == 206;
    if (!append && await part.exists()) await part.delete();

    final declared = _contentLength(response.headers);
    final total = declared > 0
        ? (append && !_hasContentRange(response.headers)
              ? existing + declared
              : declared)
        : knownTotal;
    var written = append ? existing : 0;

    final cuts =
        total > 0 &&
        (existing > 0
            ? append
            : (response.headers.value('accept-ranges') ?? '').contains(
                'bytes',
              ));
    run.size = total;
    run.total = cuts ? total : 0;
    run.offer(
      () => _leftOfFile(part, url, headers, total: run.total),
      startsOver: !cuts,
    );

    // Reported every quarter second rather than per chunk: a fast link
    // delivers hundreds of chunks a second, and each report is a row rebuilt
    // on the other side.
    final sinceReport = Stopwatch()..start();
    final sink = part.openWrite(
      mode: append ? FileMode.append : FileMode.write,
    );
    try {
      await for (final chunk in body) {
        if (cancel.isCancelled) break;
        sink.add(chunk);
        written += chunk.length;
        if (sinceReport.elapsedMilliseconds >= 250) {
          sinceReport.reset();
          onProgress(
            TransferProgress(
              completedUnits: written,
              totalUnits: total,
              sizeBytes: written,
            ),
          );
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    onProgress(
      TransferProgress(
        completedUnits: written,
        totalUnits: total,
        sizeBytes: written,
      ),
    );
    return (written: written, total: total);
  }

  /// The rest of [part] in pieces, or the whole file in one when the server
  /// gave no [total] or does not serve ranges.
  static Future<List<BackgroundFile>> _leftOfFile(
    File part,
    String url,
    Map<String, String> headers, {
    required int total,
  }) async {
    String pieceAt(int from) => DownloadLayout.awayOf('${part.path}.$from');
    if (total <= 0) {
      return [BackgroundFile(url: url, headers: headers, path: pieceAt(0))];
    }
    final have = await part.exists() ? await part.length() : 0;
    final size = math.max(_pieceBytes, ((total - have) / _maxPieces).ceil());
    return [
      for (var from = have; from < total; from += size)
        BackgroundFile(
          url: url,
          headers: headers,
          path: pieceAt(from),
          from: from,
          length: math.min(size, total - from),
        ),
    ];
  }

  static File _videoFile(String dirPath, String url) => File(
    '$dirPath/${DownloadLayout.videoStemName}'
    '${DownloadLayout.videoExtensionFor(url)}',
  );

  /// A failure the bytes already on disk can recover from: the connection,
  /// not the answer.
  static bool _resumable(DioException e) => switch (e.type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.receiveTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.connectionError => true,
    DioExceptionType.unknown =>
      e.error is SocketException || e.error is HttpException,
    _ => false,
  };

  static bool _hasContentRange(Headers headers) =>
      (headers.value('content-range') ?? '').contains('/');

  // --- playlist ------------------------------------------------------------

  Future<TransferResult> _hls({
    required _Run run,
    required _Away? away,
    int? videoHeight,
    required String dirPath,
    required String url,
    required Map<String, String> headers,
    required CancelToken cancel,
    required void Function(TransferProgress) onProgress,
  }) async {
    // With every part on disk, the playlists kept from last time will do: the
    // link may have expired since.
    final kept = away != null && away.whole ? away.texts : const {};
    Future<String> text(String url) async =>
        run.texts[url] = kept[url] ?? await _text(url, headers, cancel);

    var playlistUrl = url;
    var playlist = await text(url);
    String? master;
    ({String url, String mediaTag, String streamTag})? audio;

    if (playlist.contains('#EXT-X-STREAM-INF')) {
      final variant = _pickVariant(playlist, _baseOf(url), videoHeight);
      if (variant == null) {
        return const TransferResult.failed(
          DownloadFailureKind.notMedia,
          'no variant in the master playlist',
        );
      }
      master = playlist;
      audio = audioRendition(playlist, _baseOf(url), variant);
      playlistUrl = variant;
      playlist = await text(variant);
    }

    final video = _HlsPart(
      playlist: playlist,
      url: playlistUrl,
      segments: mediaSegments(playlist, _baseOf(playlistUrl)),
      segmentName: DownloadLayout.segmentName,
      keyName: DownloadLayout.hlsKeyName,
      mapName: DownloadLayout.hlsMapName,
    );
    if (video.segments.isEmpty) {
      return const TransferResult.failed(
        DownloadFailureKind.notMedia,
        'no segments in the playlist',
      );
    }

    // Audio that is a rendition of its own. The variant's playlist then
    // carries pictures only, and saving just that made a silent episode —
    // which finished, verified, and played without a sound.
    _HlsPart? sound;
    if (audio != null) {
      final playlist = await text(audio.url);
      final segments = mediaSegments(playlist, _baseOf(audio.url));
      if (segments.isNotEmpty) {
        sound = _HlsPart(
          playlist: playlist,
          url: audio.url,
          segments: segments,
          segmentName: DownloadLayout.audioSegmentName,
          keyName: DownloadLayout.hlsAudioKeyName,
          mapName: DownloadLayout.hlsAudioMapName,
        );
      }
    }
    final parts = [video, ?sound];

    // Keys and init segments. The playlist used to be saved with their URIs
    // untouched — pointing at the CDN, or relative to a folder that does not
    // exist on the device — so an AES-128 stream downloaded every segment and
    // then could not decrypt one of them offline, and an fMP4 stream had no
    // header to start decoding from. They are fetched like segments and the
    // playlist is rewritten to the local copies.
    for (final part in parts) {
      final aux = auxiliaryUris(part.playlist);
      for (var i = 0; i < aux.length; i++) {
        if (cancel.isCancelled) {
          return const TransferResult.failed(
            DownloadFailureKind.unknown,
            'cancelled',
          );
        }
        final entry = aux[i];
        final resolved = _resolve(entry.uri, _baseOf(part.url));
        // A `data:` key is already inline, and an `skd://` one is FairPlay,
        // which no file on disk could stand in for. Both stay as they are.
        if (!resolved.startsWith('http://') &&
            !resolved.startsWith('https://')) {
          continue;
        }
        final name = entry.isMap
            ? part.mapName(i, _mapExtensionFor(resolved))
            : part.keyName(i);
        final file = File('$dirPath/$name');
        if (!await file.exists() || await file.length() <= 0) {
          await _fetchToFile(
            url: resolved,
            file: file,
            headers: headers,
            cancel: cancel,
            attempts: _segmentAttempts,
            range: entry.range,
            // A key is sixteen raw bytes, and servers label it as anything —
            // text/plain included. The media check would refuse a good key.
            checkMedia: false,
          );
        }
        part.auxNames[entry.key] = name;
      }
    }

    // One queue over video and audio together, so the workers stay busy
    // across the boundary instead of draining at the end of each.
    final jobs = [
      for (final part in parts)
        for (var i = 0; i < part.segments.length; i++) (part: part, index: i),
    ];
    Future<List<BackgroundFile>> left() async {
      final files = <BackgroundFile>[];
      for (final (:part, :index) in jobs) {
        final file = File('$dirPath/${part.segmentName(index)}');
        if (await _isThere(file)) continue;
        final segment = part.segments[index];
        files.add(
          BackgroundFile(
            url: segment.url,
            headers: headers,
            path: DownloadLayout.awayOf(file.path),
            from: segment.range?.offset,
            length: segment.range?.length,
          ),
        );
      }
      return files;
    }

    // Slices only once the server has cut one: from a server that ignores
    // ranges the system would fetch the whole file for each of them.
    if (parts.every((p) => p.segments.every((s) => s.range == null))) {
      run.offer(left);
    }

    var bytes = 0;
    var done = 0;
    await _pool(jobs.length, _segmentWorkers, cancel, (j) async {
      final job = jobs[j];
      final segment = job.part.segments[job.index];
      final file = File('$dirPath/${job.part.segmentName(job.index)}');
      // A segment already on disk is only trusted if it is non-empty. The old
      // code trusted any file that existed, so a segment truncated by a killed
      // process was never re-fetched and the episode played to that point and
      // stopped.
      if (!await file.exists() || await file.length() <= 0) {
        final status = await _fetchToFile(
          url: segment.url,
          file: file,
          headers: headers,
          cancel: cancel,
          attempts: _segmentAttempts,
          range: segment.range,
        );
        if (status == HttpStatus.partialContent) run.offer(left);
      }
      if (cancel.isCancelled) return;
      bytes += await file.length();
      done++;
      onProgress(
        TransferProgress(
          completedUnits: done,
          totalUnits: jobs.length,
          sizeBytes: bytes,
        ),
      );
    });
    if (cancel.isCancelled) {
      return const TransferResult.failed(
        DownloadFailureKind.unknown,
        'cancelled',
      );
    }

    // The manifest first, then the playlists, the index last. The index is
    // what the verifier treats as "this download exists", so writing it last
    // means a crash in between leaves a download that still reads as
    // incomplete.
    await _writeManifest(
      dirPath: dirPath,
      kind: DownloadKind.hls,
      parts: video.segments.length,
      bytes: bytes,
      audioParts: sound?.segments.length,
    );
    final index = File('$dirPath/${DownloadLayout.hlsIndexName}');
    if (sound == null || master == null || audio == null) {
      await index.writeAsString(localPlaylist(playlist, video.auxNames));
    } else {
      await File(
        '$dirPath/${DownloadLayout.hlsVideoPlaylistName}',
      ).writeAsString(localPlaylist(video.playlist, video.auxNames));
      await File(
        '$dirPath/${DownloadLayout.hlsAudioPlaylistName}',
      ).writeAsString(
        localPlaylist(
          sound.playlist,
          sound.auxNames,
          DownloadLayout.audioSegmentName,
        ),
      );
      await index.writeAsString(
        localMaster(
          master: master,
          mediaTag: audio.mediaTag,
          streamTag: audio.streamTag,
        ),
      );
    }

    return TransferResult.success(
      artefactPath: index.path,
      completedUnits: jobs.length,
      totalUnits: jobs.length,
      sizeBytes: bytes,
    );
  }

  static final RegExp _audioGroup = RegExp(r'AUDIO="([^"]*)"');
  static final RegExp _groupId = RegExp(r'GROUP-ID="([^"]*)"');

  /// The audio rendition [variantUrl] plays with, when [master] gives its
  /// audio a playlist of its own: the group's DEFAULT=YES track, else its
  /// first. Null when the audio is inside the variant's own segments.
  @visibleForTesting
  static ({String url, String mediaTag, String streamTag})? audioRendition(
    String master,
    String base,
    String variantUrl,
  ) {
    final lines = master.split(RegExp(r'\r?\n')).map((l) => l.trim()).toList();
    String? streamTag;
    for (var i = 0; i < lines.length && streamTag == null; i++) {
      if (!lines[i].startsWith('#EXT-X-STREAM-INF')) continue;
      for (var j = i + 1; j < lines.length; j++) {
        if (lines[j].isEmpty || lines[j].startsWith('#')) continue;
        if (_resolveStatic(lines[j], base) == variantUrl) streamTag = lines[i];
        break;
      }
    }
    final group = streamTag == null
        ? null
        : _audioGroup.firstMatch(streamTag)?.group(1);
    if (group == null) return null;
    String? chosen;
    for (final line in lines) {
      if (!line.startsWith('#EXT-X-MEDIA:')) continue;
      if (!line.contains('TYPE=AUDIO')) continue;
      if (_groupId.firstMatch(line)?.group(1) != group) continue;
      if (_uriAttribute.firstMatch(line) == null) continue;
      chosen ??= line;
      if (line.contains('DEFAULT=YES')) {
        chosen = line;
        break;
      }
    }
    if (chosen == null) return null;
    return (
      url: _resolveStatic(_uriAttribute.firstMatch(chosen)!.group(1)!, base),
      mediaTag: chosen,
      streamTag: streamTag!,
    );
  }

  /// The master written beside a video and an audio playlist: the one audio
  /// track, switched on, and the one variant. Group references to anything
  /// not saved (subtitles, captions, other video angles) are dropped, or a
  /// player looks for a group that is not there.
  @visibleForTesting
  static String localMaster({
    required String master,
    required String mediaTag,
    required String streamTag,
  }) {
    final out = StringBuffer('#EXTM3U\n');
    for (final raw in master.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.startsWith('#EXT-X-VERSION') ||
          line.startsWith('#EXT-X-INDEPENDENT-SEGMENTS')) {
        out.writeln(line);
      }
    }
    var media = mediaTag.replaceFirst(
      _uriAttribute,
      'URI="${DownloadLayout.hlsAudioPlaylistName}"',
    );
    media = media.contains('DEFAULT=')
        ? media.replaceFirst(RegExp(r'DEFAULT=(YES|NO)'), 'DEFAULT=YES')
        : '$media,DEFAULT=YES';
    out.writeln(media);
    out.writeln(
      streamTag.replaceAll(
        RegExp(r',(SUBTITLES|CLOSED-CAPTIONS|VIDEO)=("[^"]*"|[A-Z]+)'),
        '',
      ),
    );
    out.writeln(DownloadLayout.hlsVideoPlaylistName);
    return out.toString();
  }

  // --- prose ---------------------------------------------------------------

  /// Every `src` an `<img>` in [html] points at, in the order they appear.
  ///
  /// A regex rather than a parser. The app does not carry an HTML parser for
  /// this, the shape being matched is one attribute on one tag, and a source
  /// that writes something this cannot see loses a picture rather than the
  /// chapter — which is the right way round for a fallback.
  ///
  /// Data URIs are skipped: the bytes are already in the document, so fetching
  /// them would write the same image to disk twice.
  static List<String> imageSources(String html) {
    final out = <String>[];
    for (final m in _imgSrc.allMatches(html)) {
      final raw = (m.group(3) ?? m.group(4) ?? m.group(5) ?? '').trim();
      if (raw.isEmpty) continue;
      if (raw.startsWith('data:')) continue;
      if (out.contains(raw)) continue;
      out.add(raw);
    }
    return out;
  }

  /// `<img ... src=` and the value after it, quoted or bare.
  static final RegExp _imgSrc = RegExp(
    r'''(<img\b[^>]*?\bsrc\s*=\s*)("([^"]*)"|'([^']*)'|([^\s>]+))''',
    caseSensitive: false,
    dotAll: true,
  );

  /// Rewrites each `src` in [replacements] to the file written beside the
  /// document.
  ///
  /// Whole-attribute replacement, not a bare string swap: a url that also
  /// appears in an `href` or in the prose itself must keep pointing where it
  /// pointed, and one url that is a prefix of another must not eat it.
  ///
  /// Used twice: once on the way to disk, to point the document at the files
  /// written beside it, and once on the way back out, to turn those names into
  /// the absolute paths the reader can actually open. One rule, so the two
  /// directions cannot disagree about what counts as a `src`.
  static String rewriteImageSources(
    String html,
    Map<String, String> replacements,
  ) {
    if (replacements.isEmpty) return html;
    return html.replaceAllMapped(_imgSrc, (m) {
      final raw = (m.group(3) ?? m.group(4) ?? m.group(5) ?? '').trim();
      final local = replacements[raw];
      if (local == null) return m.group(0)!;
      return '${m.group(1)}"$local"';
    });
  }

  /// A novel chapter: the document, and the pictures it points at.
  ///
  /// The images are fetched into the same folder and the document rewritten to
  /// name them, so what lands on disk is self-contained. That is what makes
  /// deleting the chapter delete its pictures as well — a folder goes as one
  /// thing, where an html file and a pile of images beside it would not.
  ///
  /// An image that will not fetch is left pointing at its original url rather
  /// than failing the chapter. The prose is what was asked for, and a picture
  /// that loads when there is signal and shows a gap when there is not is a far
  /// better answer than no chapter at all.
  Future<TransferResult> _prose({
    required String dirPath,
    required String html,
    required String sourceUrl,
    required Map<String, String> headers,
    required CancelToken cancel,
    required void Function(TransferProgress) onProgress,
  }) async {
    final sources = imageSources(html);
    final base = Uri.tryParse(sourceUrl);
    final replacements = <String, String>{};
    var bytes = 0;
    var done = 0;

    await _pool(sources.length, _pageWorkers, cancel, (i) async {
      final resolved = _absolute(sources[i], base);
      if (resolved == null) return;
      final name = DownloadLayout.pageName(
        i,
        DownloadLayout.imageExtensionFor(resolved),
      );
      final file = File('$dirPath/$name');
      try {
        if (!await file.exists() || await file.length() <= 0) {
          await _fetchToFile(
            url: resolved,
            file: file,
            headers: headers,
            cancel: cancel,
            attempts: _segmentAttempts,
          );
        }
        bytes += await file.length();
        replacements[sources[i]] = name;
      } catch (e) {
        if (cancel.isCancelled) return;
        debugPrint('[downloads] chapter image ${sources[i]} failed: $e');
      }
      done++;
      onProgress(
        TransferProgress(
          completedUnits: done,
          totalUnits: sources.length + 1,
          sizeBytes: bytes,
        ),
      );
    });
    if (cancel.isCancelled) {
      return const TransferResult.failed(
        DownloadFailureKind.unknown,
        'cancelled',
      );
    }

    final document = rewriteImageSources(html, replacements);
    final file = File('$dirPath/${DownloadLayout.chapterHtmlName}');
    await file.writeAsString(document, flush: true);
    bytes += await file.length();

    await _writeManifest(
      dirPath: dirPath,
      kind: DownloadKind.manga,
      parts: replacements.length + 1,
      bytes: bytes,
    );

    return TransferResult.success(
      artefactPath: dirPath,
      completedUnits: sources.length + 1,
      totalUnits: sources.length + 1,
      sizeBytes: bytes,
    );
  }

  /// A page-relative `src` against the chapter's own url.
  ///
  /// Null when there is nothing fetchable — a relative path with no base to
  /// resolve against, or a scheme that is not http(s). The caller leaves the
  /// original `src` alone then, so the picture still loads online.
  static String? _absolute(String src, Uri? base) {
    final uri = Uri.tryParse(src);
    if (uri == null) return null;
    final resolved = uri.hasScheme ? uri : base?.resolveUri(uri);
    if (resolved == null) return null;
    if (resolved.scheme != 'http' && resolved.scheme != 'https') return null;
    return resolved.toString();
  }

  // --- pages ---------------------------------------------------------------

  Future<TransferResult> _pages({
    required _Run run,
    required String dirPath,
    required List<String> pageUrls,
    List<Map<String, String>> imageHeaders = const [],
    required Map<String, String> headers,
    required CancelToken cancel,
    required void Function(TransferProgress) onProgress,
  }) async {
    if (pageUrls.isEmpty) {
      return const TransferResult.failed(
        DownloadFailureKind.notMedia,
        'the chapter has no pages',
      );
    }

    File fileOf(int i) {
      final extension = DownloadLayout.imageExtensionFor(pageUrls[i]);
      return File('$dirPath/${DownloadLayout.pageName(i, extension)}');
    }

    Map<String, String> headersOf(int i) => mergeHttpHeaders([
      headers,
      if (i < imageHeaders.length) imageHeaders[i],
    ]);

    run.offer(
      () async => [
        for (var i = 0; i < pageUrls.length; i++)
          if (!await _isThere(fileOf(i)))
            BackgroundFile(
              url: pageUrls[i],
              headers: headersOf(i),
              path: DownloadLayout.awayOf(fileOf(i).path),
            ),
      ],
    );

    var bytes = 0;
    var done = 0;
    await _pool(pageUrls.length, _pageWorkers, cancel, (i) async {
      final file = fileOf(i);
      if (!await file.exists() || await file.length() <= 0) {
        await _fetchToFile(
          url: pageUrls[i],
          file: file,
          headers: headersOf(i),
          cancel: cancel,
          attempts: _segmentAttempts,
        );
      }
      if (cancel.isCancelled) return;
      bytes += await file.length();
      done++;
      onProgress(
        TransferProgress(
          completedUnits: done,
          totalUnits: pageUrls.length,
          sizeBytes: bytes,
        ),
      );
    });
    if (cancel.isCancelled) {
      return const TransferResult.failed(
        DownloadFailureKind.unknown,
        'cancelled',
      );
    }

    await _writeManifest(
      dirPath: dirPath,
      kind: DownloadKind.manga,
      parts: pageUrls.length,
      bytes: bytes,
    );

    return TransferResult.success(
      artefactPath: dirPath,
      completedUnits: pageUrls.length,
      totalUnits: pageUrls.length,
      sizeBytes: bytes,
    );
  }

  // --- away ----------------------------------------------------------------

  /// Puts in place what the system fetched while the app was away. Null when
  /// nothing had been handed to it.
  Future<_Away?> _adopt({
    required _Run run,
    required String dirPath,
    required DownloadKind kind,
    required String url,
    required void Function(TransferProgress) onProgress,
  }) async {
    final record = _awayRecord(dirPath);
    if (!await record.exists()) return null;
    var json = const <String, dynamic>{};
    try {
      json = jsonDecode(await record.readAsString()) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[downloads] hand-over record unreadable: $e');
    }
    final files = [
      await for (final entity in Directory(dirPath).list(followLinks: false))
        if (entity is File && entity.path.endsWith(DownloadLayout.awaySuffix))
          entity,
    ];
    if (json['url'] != url) {
      // The row has another link now, and these may be of another rendition.
      for (final file in files) {
        await file.delete();
      }
      await record.delete();
      return null;
    }

    var total = (json['total'] as num?)?.toInt() ?? 0;
    if (kind == DownloadKind.video) {
      final part = File(DownloadLayout.partOf(_videoFile(dirPath, url).path));
      final complete = await _stitch(run, part, files, total, onProgress);
      final have = await _sizeOf(part);
      if (total <= 0 && complete) total = have;
      return _Away(total: total, whole: total > 0 && have >= total);
    }

    for (final file in files) {
      final place = File(
        file.path.substring(
          0,
          file.path.length - DownloadLayout.awaySuffix.length,
        ),
      );
      if (await _isThere(place) || !await _isMedia(file)) {
        await file.delete();
      } else {
        await file.rename(place.path);
        // What Dart had of it when it stopped.
        final part = File(DownloadLayout.partOf(place.path));
        if (await part.exists()) await part.delete();
      }
    }
    var whole = true;
    for (final name in json['left'] as List? ?? const []) {
      whole = whole && await _isThere(File('$dirPath/$name'));
    }
    return _Away(
      whole: whole,
      texts: Map<String, String>.from(json['texts'] as Map? ?? const {}),
    );
  }

  /// Adds to [part] the pieces that follow on from it and drops the others.
  /// True when one of them was the whole file. A piece is deleted only once it
  /// is in, so being killed half way through one costs nothing.
  static Future<bool> _stitch(
    _Run run,
    File part,
    List<File> files,
    int total,
    void Function(TransferProgress) onProgress,
  ) async {
    int fromOf(File file) {
      final name = file.path.substring(
        0,
        file.path.length - DownloadLayout.awaySuffix.length,
      );
      return int.tryParse(name.substring(name.lastIndexOf('.') + 1)) ?? -1;
    }

    var complete = false;
    final pieces = [for (final file in files) (from: fromOf(file), file: file)]
      ..sort((a, b) => a.from.compareTo(b.from));
    for (final (:from, :file) in pieces) {
      if (run.stop.isCancelled) break;
      final have = await _sizeOf(part);
      final size = await _sizeOf(file);
      if (from == 0 && size >= have && await _isMedia(file)) {
        await file.rename(part.path);
        complete = total <= 0;
      } else {
        if (from > 0 && from <= have && from + size > have) {
          await file
              .openRead(have - from)
              .pipe(part.openWrite(mode: FileMode.append));
        }
        await file.delete();
      }
      final now = await _sizeOf(part);
      onProgress(
        TransferProgress(
          completedUnits: now,
          totalUnits: total,
          sizeBytes: now,
        ),
      );
    }
    return complete;
  }

  static Future<void> _writeAway(
    String dirPath, {
    required String url,
    required _Run run,
    required List<BackgroundFile> files,
  }) => _awayRecord(dirPath).writeAsString(
    jsonEncode({
      'url': url,
      'total': run.total,
      'texts': run.texts,
      'left': [
        for (final file in files)
          file.path.substring(
            file.path.lastIndexOf('/') + 1,
            file.path.length - DownloadLayout.awaySuffix.length,
          ),
      ],
    }),
    flush: true,
  );

  static File _awayRecord(String dirPath) =>
      File('$dirPath/${DownloadLayout.awayRecordName}');

  /// A url the app itself answers, which nothing can fetch once it is
  /// suspended.
  static bool _servedByApp(String url) {
    final host = Uri.tryParse(url)?.host;
    return host == '127.0.0.1' || host == 'localhost';
  }

  static Future<int> _sizeOf(File file) async =>
      await file.exists() ? await file.length() : 0;

  static Future<bool> _isThere(File file) async => await _sizeOf(file) > 0;

  /// The test [_mediaBody] makes, for a file that is already here.
  static Future<bool> _isMedia(File file) async {
    final head = BytesBuilder(copy: false);
    await file.openRead(0, webPageSniffBytes).forEach(head.add);
    return head.isNotEmpty && !looksLikeWebPage(head.takeBytes());
  }

  // --- helpers -------------------------------------------------------------

  /// Fetches one part, retrying a transient failure with a short backoff.
  /// Answers with the status it came under, or 0 when it was stopped.
  ///
  /// Streamed to the `.part` file as it arrives. It used to be read whole into
  /// memory first — every segment and every page a full byte array on the
  /// heap before a single byte reached the disk, which on a 4K segment is tens
  /// of megabytes held for nothing.
  Future<int> _fetchToFile({
    required String url,
    required File file,
    required Map<String, String> headers,
    required CancelToken cancel,
    required int attempts,
    HlsByteRange? range,
    bool checkMedia = true,
  }) async {
    final part = File(DownloadLayout.partOf(file.path));
    Object? lastError;
    for (var attempt = 0; attempt < attempts; attempt++) {
      if (cancel.isCancelled) return 0;
      try {
        final response = await _dio.get<ResponseBody>(
          url,
          cancelToken: cancel,
          options: Options(
            headers: {
              ...headers,
              if (range != null)
                'Range':
                    'bytes=${range.offset}-${range.offset + range.length - 1}',
            },
            responseType: ResponseType.stream,
          ),
        );
        final body = checkMedia
            ? await _mediaBody(
                response.data!.stream,
                response.headers.value('content-type'),
              )
            : response.data!.stream;
        // A server that ignores the Range header sends the whole file. The
        // slice is cut out of it rather than saving every segment as a full
        // copy of the one file they all live in.
        var skip = range != null && response.statusCode != 206
            ? range.offset
            : 0;
        var want = range?.length ?? -1;
        var written = 0;
        final sink = part.openWrite();
        try {
          await for (var chunk in body) {
            if (cancel.isCancelled) break;
            if (skip > 0) {
              if (chunk.length <= skip) {
                skip -= chunk.length;
                continue;
              }
              chunk = Uint8List.sublistView(chunk, skip);
              skip = 0;
            }
            if (want >= 0 && chunk.length > want - written) {
              chunk = Uint8List.sublistView(chunk, 0, want - written);
            }
            sink.add(chunk);
            written += chunk.length;
            if (want >= 0 && written >= want) break;
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
        if (cancel.isCancelled) {
          if (await part.exists()) await part.delete();
          return 0;
        }
        if (written <= 0) {
          throw const _NotMediaException('empty part');
        }
        if (await file.exists()) await file.delete();
        await part.rename(file.path);
        return response.statusCode ?? 0;
      } on _NotMediaException {
        rethrow;
      } catch (e) {
        lastError = e;
        // A cancel is not a failure to retry; it is the viewer asking to stop.
        if (e is DioException && CancelToken.isCancel(e)) return 0;
        // 400ms, 800ms, 1600ms. Long enough to ride out a blip, short enough
        // that a thousand-segment episode does not stall for minutes on a
        // host that is genuinely gone.
        await Future<void>.delayed(
          Duration(milliseconds: 400 * (1 << attempt)),
        );
      }
    }
    throw lastError ?? Exception('could not fetch $url');
  }

  Future<String> _text(
    String url,
    Map<String, String> headers,
    CancelToken cancel,
  ) async {
    final response = await _dio.get<String>(
      url,
      cancelToken: cancel,
      options: Options(headers: headers, responseType: ResponseType.plain),
    );
    return response.data ?? '';
  }

  /// A playlist and its segments describe how many parts there are; a manifest
  /// records that so a later launch can check.
  Future<void> _writeManifest({
    required String dirPath,
    required DownloadKind kind,
    required int parts,
    required int bytes,
    int? audioParts,
  }) async {
    final file = File('$dirPath/${DownloadLayout.manifestName}');
    await file.writeAsString(
      jsonEncode({
        'kind': kind.id,
        'parts': parts,
        'audioParts': ?audioParts,
        'bytes': bytes,
        'writtenAt': DateTime.now().millisecondsSinceEpoch,
      }),
    );
  }

  /// [body], refused before a byte is written if it opens as a web page.
  ///
  /// A challenge or error page served as 200 used to be saved under a video's
  /// name. The Content-Type was the test, and the HLS CDNs behind vidapi and
  /// anikoto label real MPEG-TS segments `text/html` — every one of their
  /// episodes failed on its first disguised segment while the same stream
  /// played. The first bytes decide now (see [looksLikeWebPage]); the type is
  /// only quoted in the message.
  static Future<Stream<Uint8List>> _mediaBody(
    Stream<Uint8List> body,
    String? contentType,
  ) async {
    final it = StreamIterator(body);
    final head = BytesBuilder(copy: false);
    try {
      while (head.length < webPageSniffBytes && await it.moveNext()) {
        head.add(it.current);
      }
    } catch (_) {
      await it.cancel();
      rethrow;
    }
    final first = head.takeBytes();
    if (looksLikeWebPage(
      first.length > webPageSniffBytes
          ? Uint8List.sublistView(first, 0, webPageSniffBytes)
          : first,
    )) {
      await it.cancel();
      throw _NotMediaException(
        'not media: the server answered with a web page '
        '(${contentType ?? 'no type'})',
      );
    }
    return _replay(first, it);
  }

  /// The bytes [_mediaBody] read ahead, then the rest of the body.
  static Stream<Uint8List> _replay(
    Uint8List first,
    StreamIterator<Uint8List> rest,
  ) async* {
    try {
      if (first.isNotEmpty) yield first;
      while (await rest.moveNext()) {
        yield rest.current;
      }
    } finally {
      await rest.cancel();
    }
  }

  int _contentLength(Headers headers) {
    // A ranged response reports the WHOLE size in Content-Range; only the
    // remainder in Content-Length. Reading the wrong one is how a resumed
    // download reports 40% for a file that is nearly finished.
    final range = headers.value('content-range');
    if (range != null) {
      final total = RegExp(r'/(\d+)$').firstMatch(range.trim())?.group(1);
      final parsed = int.tryParse(total ?? '');
      if (parsed != null && parsed > 0) return parsed;
    }
    return int.tryParse(headers.value('content-length') ?? '') ?? 0;
  }

  String _baseOf(String url) {
    final at = url.lastIndexOf('/');
    return at > 0 ? url.substring(0, at + 1) : url;
  }

  String _resolve(String path, String base) => _resolveStatic(path, base);

  static String _resolveStatic(String path, String base) {
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    try {
      return Uri.parse(base).resolve(path).toString();
    } catch (_) {
      return '$base$path';
    }
  }

  /// Runs [task] for every index below [count], [workers] at a time.
  ///
  /// The first failure stops new work from being handed out; the parts in
  /// flight finish (or fail) and then it is rethrown. A cancel stops the
  /// hand-out the same way and returns quietly — the caller asks the token.
  static Future<void> _pool(
    int count,
    int workers,
    CancelToken cancel,
    Future<void> Function(int index) task,
  ) async {
    var next = 0;
    Object? error;
    StackTrace? trace;
    Future<void> worker() async {
      while (error == null && !cancel.isCancelled) {
        final i = next++;
        if (i >= count) return;
        try {
          await task(i);
        } catch (e, st) {
          error ??= e;
          trace ??= st;
          return;
        }
      }
    }

    await Future.wait([
      for (var w = 0; w < (count < workers ? count : workers); w++) worker(),
    ]);
    if (error != null) Error.throwWithStackTrace(error!, trace!);
  }

  /// The rendition to save out of a master playlist: the best one.
  ///
  /// This used to return whichever variant was listed first. Packagers commonly
  /// order a master lowest-bitrate-first — a client is supposed to start
  /// conservatively and adapt upward — so "first" meant the file on disk was
  /// the 480p rendition of a stream the player had been showing at 1080p. The
  /// download completed, sat in the list, and looked blurry, with nothing on
  /// screen to suggest a quality had been chosen at all.
  ///
  /// Nobody downloads a film in order to watch the smallest copy of it, so the
  /// best rendition is the answer rather than a setting.
  String? _pickVariant(String playlist, String base, int? height) {
    final uri = Uri.tryParse(base);
    if (uri == null) return null;
    final variant = selectHlsVariant(playlist, uri, height);
    if (variant != null) return variant.url;

    // A master whose variants state neither a name nor a RESOLUTION: the
    // highest bitrate that carries a picture. "First" was the smallest here
    // too — Apple's own sample lists 232 kbps ahead of 1.9 Mbps.
    final best = bestByBandwidth(playlist, base);
    if (best != null) return best;
    final lines = playlist.split('\n');
    for (var i = 0; i < lines.length; i++) {
      if (!lines[i].startsWith('#EXT-X-STREAM-INF')) continue;
      for (var j = i + 1; j < lines.length; j++) {
        final line = lines[j].trim();
        if (line.isEmpty || line.startsWith('#')) continue;
        return _resolve(line, base);
      }
    }
    return null;
  }

  /// Every media segment in [playlist], resolved against [base], with the
  /// slice of its file when the playlist says `#EXT-X-BYTERANGE`.
  ///
  /// A byte-range playlist names one file for every segment. Read as plain
  /// urls it downloaded that whole file once per segment — a 1 GB episode
  /// became hundreds of gigabytes, or a full disk.
  @visibleForTesting
  static List<({String url, HlsByteRange? range})> mediaSegments(
    String playlist,
    String base,
  ) {
    final out = <({String url, HlsByteRange? range})>[];
    // Where the previous slice of each file ended: a BYTERANGE with no offset
    // continues from there.
    final ends = <String, int>{};
    ({int length, int? offset})? pending;
    for (final raw in playlist.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXT-X-BYTERANGE:')) {
        pending = _byteRange(line.substring('#EXT-X-BYTERANGE:'.length));
        continue;
      }
      if (line.startsWith('#')) continue;
      final url = _resolveStatic(line, base);
      HlsByteRange? range;
      final p = pending;
      if (p != null) {
        final offset = p.offset ?? ends[url] ?? 0;
        range = (offset: offset, length: p.length);
        ends[url] = offset + p.length;
      }
      pending = null;
      out.add((url: url, range: range));
    }
    return out;
  }

  /// `length[@offset]`, as `#EXT-X-BYTERANGE` and `BYTERANGE=` write it.
  static ({int length, int? offset})? _byteRange(String raw) {
    final m = RegExp(r'^\s*"?(\d+)(?:@(\d+))?"?').firstMatch(raw);
    final length = int.tryParse(m?.group(1) ?? '');
    if (length == null || length <= 0) return null;
    return (length: length, offset: int.tryParse(m?.group(2) ?? ''));
  }

  static final RegExp _bandwidth = RegExp(r'[^-]BANDWIDTH=(\d+)');
  static final RegExp _codecs = RegExp(r'CODECS="([^"]*)"');

  /// The variant with the highest BANDWIDTH, leaving out audio-only ones.
  @visibleForTesting
  static String? bestByBandwidth(String playlist, String base) {
    final lines = playlist.split(RegExp(r'\r?\n'));
    String? best;
    var bestBandwidth = 0;
    for (var i = 0; i < lines.length; i++) {
      final tag = lines[i].trim();
      if (!tag.startsWith('#EXT-X-STREAM-INF')) continue;
      final codecs = _codecs.firstMatch(tag)?.group(1)?.toLowerCase();
      if (codecs != null && _audioOnly(codecs)) continue;
      final bw = int.tryParse(_bandwidth.firstMatch(tag)?.group(1) ?? '') ?? 0;
      String? uri;
      for (var j = i + 1; j < lines.length; j++) {
        final line = lines[j].trim();
        if (line.isEmpty || line.startsWith('#')) continue;
        uri = line;
        break;
      }
      if (uri == null || bw <= bestBandwidth) continue;
      best = _resolveStatic(uri, base);
      bestBandwidth = bw;
    }
    return best;
  }

  static bool _audioOnly(String codecs) => codecs
      .split(',')
      .map((c) => c.trim())
      .where((c) => c.isNotEmpty)
      .every(
        (c) =>
            c.startsWith('mp4a') ||
            c.startsWith('ac-3') ||
            c.startsWith('ec-3') ||
            c.startsWith('opus') ||
            c.startsWith('flac'),
      );

  static final RegExp _uriAttribute = RegExp(r'URI="([^"]*)"');
  static final RegExp _byteRangeAttribute = RegExp(r',?BYTERANGE="([^"]*)"');

  /// How one key or init-segment line is told apart from another: its URI,
  /// and for an init segment cut from a larger file, the slice.
  static String _auxKey(String uri, String? byteRange) =>
      byteRange == null ? uri : '$uri#$byteRange';

  /// The key and init-segment URIs a media playlist refers to, each once, in
  /// the order they first appear.
  ///
  /// `METHOD=NONE` keys carry no file and are left out.
  @visibleForTesting
  static List<({String uri, bool isMap, String key, HlsByteRange? range})>
  auxiliaryUris(String playlist) {
    final out = <({String uri, bool isMap, String key, HlsByteRange? range})>[];
    final seen = <String>{};
    for (final raw in playlist.split('\n')) {
      final line = raw.trim();
      final isKey = line.startsWith('#EXT-X-KEY:');
      final isMap = line.startsWith('#EXT-X-MAP:');
      if (!isKey && !isMap) continue;
      if (isKey && line.contains('METHOD=NONE')) continue;
      final uri = _uriAttribute.firstMatch(line)?.group(1);
      if (uri == null || uri.isEmpty) continue;
      final rawRange = isMap
          ? _byteRangeAttribute.firstMatch(line)?.group(1)
          : null;
      final key = _auxKey(uri, rawRange);
      if (!seen.add(key)) continue;
      final parsed = rawRange == null ? null : _byteRange(rawRange);
      out.add((
        uri: uri,
        isMap: isMap,
        key: key,
        range: parsed == null
            ? null
            : (offset: parsed.offset ?? 0, length: parsed.length),
      ));
    }
    return out;
  }

  /// [original] pointed at the files on disk: segments by position, and every
  /// key or init-segment URI found in [auxNames] replaced by its local name.
  @visibleForTesting
  static String localPlaylist(
    String original, [
    Map<String, String> auxNames = const {},
    String Function(int index) segmentName = DownloadLayout.segmentName,
  ]) {
    var index = 0;
    final out = StringBuffer();
    for (final line in original.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        out.writeln(trimmed);
      } else if (trimmed.startsWith('#EXT-X-BYTERANGE:')) {
        // Each slice is its own file on disk now; the range would be read
        // against that file and point past its end.
        continue;
      } else if (trimmed.startsWith('#')) {
        if (auxNames.isEmpty) {
          out.writeln(trimmed);
          continue;
        }
        final range = trimmed.startsWith('#EXT-X-MAP:')
            ? _byteRangeAttribute.firstMatch(trimmed)?.group(1)
            : null;
        final uri = _uriAttribute.firstMatch(trimmed)?.group(1);
        final local = uri == null ? null : auxNames[_auxKey(uri, range)];
        if (local == null) {
          out.writeln(trimmed);
          continue;
        }
        var rewritten = trimmed.replaceFirst(_uriAttribute, 'URI="$local"');
        if (range != null) {
          rewritten = rewritten.replaceFirst(_byteRangeAttribute, '');
        }
        out.writeln(rewritten);
      } else {
        out.writeln(segmentName(index++));
      }
    }
    return out.toString();
  }

  String _mapExtensionFor(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    for (final ext in const ['.mp4', '.m4s', '.m4v', '.cmfv', '.ts']) {
      if (path.endsWith(ext)) return ext;
    }
    return '.mp4';
  }

  void dispose() => _dio.close(force: true);
}

/// Kept out of the class so `debugPrint` has somewhere to live without pulling
/// Flutter into the transfer path's signatures.
void logTransfer(String message) => debugPrint('[downloads] $message');

/// A transfer under way, and how it is asked to leave.
class _Run {
  _Run({required bool leaving, required this.stays}) : _leaving = leaving;

  /// Nobody else could go on with it.
  final bool stays;

  /// Ends what is in flight, for a cancel and for leaving alike.
  final CancelToken stop = CancelToken();

  /// What is still to fetch, once the transfer knows.
  Future<List<BackgroundFile>> Function()? left;

  /// Size of a single file as the server gave it, and the same again only if
  /// it is served in ranges.
  int size = 0;
  int total = 0;

  /// The playlists as they were read, by url.
  final Map<String, String> texts = {};

  bool _leaving;
  bool _lastCall = false;
  bool _startsOver = false;

  /// Whether it stopped to leave, rather than for good.
  bool isLeaving = false;

  void offer(
    Future<List<BackgroundFile>> Function() left, {
    bool startsOver = false,
  }) {
    this.left = left;
    // Nothing has arrived yet, so nothing is lost by leaving now.
    _startsOver = false;
    _go();
    _startsOver = startsOver;
  }

  void leave({required bool lastCall}) {
    _leaving = true;
    _lastCall |= lastCall;
    _go();
  }

  void stay() => _leaving = _lastCall = false;

  void cancel() {
    if (!stop.isCancelled) stop.cancel('cancelled');
  }

  void _go() {
    if (!_leaving || stays || left == null || stop.isCancelled) return;
    if (_startsOver && !_lastCall) return;
    isLeaving = true;
    stop.cancel('leaving');
  }
}

/// What was found of a transfer that had been handed to the system.
class _Away {
  const _Away({this.total = 0, this.texts = const {}, required this.whole});

  final int total;
  final Map<String, String> texts;

  /// Nothing is missing any more.
  final bool whole;
}

/// One media playlist of a download — the video's, or its separate audio's —
/// and the names its files take on disk.
class _HlsPart {
  _HlsPart({
    required this.playlist,
    required this.url,
    required this.segments,
    required this.segmentName,
    required this.keyName,
    required this.mapName,
  });

  final String playlist;
  final String url;
  final List<({String url, HlsByteRange? range})> segments;
  final String Function(int index) segmentName;
  final String Function(int index) keyName;
  final String Function(int index, String extension) mapName;

  /// Remote key/init references to their local names.
  final Map<String, String> auxNames = {};
}
