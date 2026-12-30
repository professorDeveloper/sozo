import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/domain/continue_watching.dart';
import 'package:soplay/features/manga/data/chapter_read_store.dart';

/// Whether the chapter [item] was left in is marked as read.
bool chapterRead(HistoryItem item) {
  final number = item.episodeNumber;
  return number != null &&
      isReading(item) &&
      ChapterReadStore().isRead(item.provider, item.contentUrl, number);
}
