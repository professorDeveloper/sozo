import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/comments/domain/comment_thread.dart';
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';

/// The threads of the catalogue titles this device plays from [source], so a
/// comment left on the catalogue's page is there again when the title is
/// opened from My List or History.
List<CommentThread> linkedThreads(CommentThread source) {
  if (!getIt.isRegistered<HiveService>()) return const [];
  final threads = <CommentThread>[];
  for (final MapEntry(:key, :value)
      in getIt<HiveService>().catalogueLinks.entries) {
    if (!value.contains(source.contentUrl)) continue;
    final link = CatalogueLink.decode(value);
    if (link == null ||
        link.approximate ||
        link.providerId != source.provider ||
        link.contentUrl != source.contentUrl) {
      continue;
    }
    final cut = key.indexOf('|');
    if (cut <= 0) continue;
    threads.add((
      provider: key.substring(0, cut),
      contentUrl: key.substring(cut + 1),
    ));
  }
  return threads;
}
