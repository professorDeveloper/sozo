import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:soplay/features/archive/data/archive_bridge.dart';
import 'package:soplay/features/archive/data/archive_client.dart';
import 'package:soplay/features/archive/domain/archive_files.dart';
import 'package:soplay/features/archive/domain/archive_item.dart';

/// A real answer of archive.org, cut down.
Map<String, dynamic> fixture(String name) =>
    jsonDecode(File('test/fixtures/archive_$name.json').readAsStringSync())
        as Map<String, dynamic>;

ArchiveItem itemOf(Map<String, dynamic> record) =>
    ArchiveItem(record['metadata'] as Map<String, dynamic>);

List<ArchiveFile> filesOf(Map<String, dynamic> record) =>
    ArchiveFiles.parse(record['files']);

/// Answers a search by the first of [searches] whose key is in its query, and
/// an item by its identifier. A number is an HTTP status.
class FakeArchive implements HttpClientAdapter {
  FakeArchive({this.searches = const {}, this.items = const {}});

  Map<String, Object?> searches;
  Map<String, Object?> items;
  final List<Uri> asked = [];
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    asked.add(options.uri);
    requests.add(options);
    final path = options.uri.path;
    final Object? answer;
    if (path == '/advancedsearch.php') {
      final q = options.uri.queryParameters['q'] ?? '';
      answer = searches.entries
          .where((e) => q.contains(e.key))
          .map((e) => e.value)
          .firstOrNull;
    } else {
      answer = items[path.split('/').last] ?? const <String, dynamic>{};
    }
    if (answer is Exception) throw answer;
    if (answer is int) return ResponseBody.fromString('', answer);
    return ResponseBody.fromString(
      jsonEncode(
        answer ??
            {
              'response': {'numFound': 0, 'docs': const []},
            },
      ),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

final DateTime today = DateTime(2026, 12, 30);

ArchiveClient clientOf(FakeArchive web, {DateTime Function()? now}) =>
    ArchiveClient(dio: Dio()..httpClientAdapter = web, now: now ?? () => today);

ArchiveBridge bridgeOf(FakeArchive web, {DateTime Function()? now}) =>
    ArchiveBridge(
      client: clientOf(web, now: now),
      label: (key) => key,
      now: now ?? () => today,
      placePosters: () async {},
    );
