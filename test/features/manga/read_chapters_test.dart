// A read mark belongs to a chapter, not to the row it was in.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/manga/data/chapter_read_store.dart';
import 'package:soplay/features/manga/data/read_chapters.dart';

const _p = 'mn:1';
const _url = 'https://source.test/manga/x';

List<EpisodeEntity> list(List<String> labels) => [
  for (final (i, label) in labels.indexed)
    EpisodeEntity(episode: i + 1, label: label, mediaRef: '$i'),
];

void main() {
  late ReadChapters reads;
  late ChapterReadStore store;

  setUp(() async {
    await Hive.openBox(AppConstants.historyBox, bytes: Uint8List(0));
    store = ChapterReadStore();
    reads = ReadChapters(store: store);
  });
  tearDown(Hive.close);

  Set<int> among(List<EpisodeEntity> chapters) =>
      reads.among(_p, _url, chapters);

  test('an extra filed among old chapters does not move the marks', () async {
    final before = list(['Ch. 1', 'Ch. 2', 'Ch. 3']);
    await reads.mark(_p, _url, before, [1, 2]);
    expect(among(before), {1, 2});

    final after = list(['Ch. 1', 'Ch. 1.5', 'Ch. 2', 'Ch. 3']);
    expect(among(after), {1, 3});
  });

  test('marks kept by place are turned into chapters once', () async {
    await store.mark(_p, _url, [1, 2]);
    expect(among(list(['Ch. 1', 'Ch. 2', 'Ch. 3'])), {1, 2});
    expect(store.marks(_p, _url).names, {'1', '2'});

    expect(among(list(['Ch. 0.5', 'Ch. 1', 'Ch. 2', 'Ch. 3'])), {2, 3});
  });

  test('a place the list does not reach is kept for when it does', () async {
    await store.mark(_p, _url, [1, 3]);
    expect(among(list(['Ch. 1', 'Ch. 2'])), {1});
    expect(among(list(['Ch. 1', 'Ch. 2', 'Ch. 3'])), {1, 3});
  });

  test('a chapter with a name and no number keeps its mark by name', () async {
    await reads.mark(_p, _url, list(['Ch. 1', 'Afterword']), [2]);
    expect(among(list(['Ch. 1', 'Ch. 2', 'Afterword'])), {3});
  });

  test('chapter 1 of one volume is not chapter 1 of the next', () async {
    final chapters = list(['Vol. 1 Ch. 1', 'Vol. 2 Ch. 1']);
    await reads.mark(_p, _url, chapters, [1]);
    expect(among(chapters), {1});
    await reads.mark(_p, _url, chapters, [2]);
    await reads.unmark(_p, _url, chapters, [1]);
    expect(among(chapters), {2});
  });

  test('read in one group is read in all, and unread too', () async {
    const chapters = [
      EpisodeEntity(episode: 1, label: 'Ch. 1', mediaRef: 'a', scanlator: 'A'),
      EpisodeEntity(episode: 2, label: 'Ch. 1', mediaRef: 'b', scanlator: 'B'),
    ];
    await reads.mark(_p, _url, chapters, [1]);
    expect(among(chapters), {1, 2});
    await reads.unmark(_p, _url, chapters, [2]);
    expect(among(chapters), isEmpty);
  });

  test('whoever reads places still finds them, as the list last was', () async {
    await reads.mark(_p, _url, list(['Ch. 1', 'Ch. 2']), [2]);
    expect(store.read(_p, _url), {2});
    among(list(['Ch. 1', 'Ch. 1.5', 'Ch. 2']));
    expect(store.read(_p, _url), {3});
  });

  test('a download is asked about by its name', () async {
    await reads.mark(_p, _url, list(['Ch. 1', 'Ch. 1.5', 'Ch. 2']), [3]);
    bool isRead(String label, int episode) =>
        reads.isRead(_p, _url, label: label, episode: episode);
    // Saved as the second chapter, before 1.5 was filed ahead of it.
    expect(isRead('Ch. 2', 2), isTrue);
    expect(isRead('Ch. 3', 3), isFalse);
  });

  test('marks go along to another source', () async {
    await reads.mark(_p, _url, list(['Ch. 1', 'Ch. 2']), [2]);
    await store.move(
      fromProvider: _p,
      from: _url,
      provider: 'mn:2',
      to: 'https://b/x',
      places: const {2: 7},
    );
    expect(store.marks(_p, _url).isEmpty, isTrue);
    expect(
      reads.among('mn:2', 'https://b/x', list(['Ch. 0', 'Ch. 1', 'Ch. 2'])),
      {3},
    );
  });

  test('ticks of a series stay plain episode numbers when moved', () async {
    await store.mark('src', _url, [1, 2]);
    await store.move(
      fromProvider: 'src',
      from: _url,
      provider: 'other',
      to: 'https://b/x',
      places: const {2: 14},
    );
    final moved = store.marks('other', 'https://b/x');
    expect(moved.names, isEmpty);
    expect(moved.places, {1, 14});
  });
}
