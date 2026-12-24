// The file the app and its background isolates talk through: what happens
// when more than one write of the snapshot is in the air at once, which is
// every launch.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/notifications/data/notification_prefs.dart';
import 'package:soplay/features/tracker/data/release_inbox.dart';

void main() {
  late Directory dir;
  late ReleaseInbox inbox;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('sozo_release_inbox');
    inbox = ReleaseInbox(dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  ReleaseWatchSnapshot of(int count) => ReleaseWatchSnapshot(
    titles: [
      WatchedTitle(
        provider: 'cs:a',
        contentUrl: 'a',
        title: 'A',
        count: count,
      ),
    ],
    prefs: const NotificationPrefs(),
    scope: 'kid',
  );

  test('writes started together all finish, and the last one is on disk', () async {
    // The app writes one as it comes up, the drain writes one after it, and
    // a change to follows writes another — all unawaited. They shared one
    // snapshot.json.tmp: the first rename carried the file away and every
    // later one threw PathNotFoundException onto the log.
    await Future.wait([
      for (var i = 1; i <= 8; i++) inbox.writeSnapshot(of(i)),
    ]);
    expect(inbox.readSnapshot()?.titles.single.count, 8);
  });

  test('a write is never half a file to whoever reads next', () async {
    final writes = [for (var i = 1; i <= 6; i++) inbox.writeSnapshot(of(i))];
    // Read while they are going: a reader only ever sees a snapshot that
    // was finished, because each is renamed into place whole.
    for (var i = 0; i < 6; i++) {
      final seen = inbox.readSnapshot();
      if (seen != null) expect(seen.titles.single.count, inInclusiveRange(1, 6));
      await Future<void>.delayed(Duration.zero);
    }
    await Future.wait(writes);
    expect(inbox.readSnapshot()?.titles.single.count, 6);
  });

  test('nothing is left behind for the next launch to read', () async {
    await Future.wait([
      for (var i = 1; i <= 5; i++) inbox.writeSnapshot(of(i)),
    ]);
    final left = dir
        .listSync()
        .whereType<File>()
        .map((f) => f.uri.pathSegments.last)
        .toList();
    expect(left, ['snapshot.json'], reason: 'no temp files survive a write');
  });

  test('events keep their own names and are not taken for snapshots', () async {
    await inbox.post(
      const ReleaseEvent(
        kind: ReleaseEventKind.release,
        provider: 'cs:a',
        contentUrl: 'a',
        episode: 3,
      ),
    );
    await inbox.writeSnapshot(of(1));
    expect(inbox.peek(), hasLength(1));
    expect(inbox.drain().single.episode, 3);
    expect(inbox.readSnapshot()?.titles.single.count, 1);
  });

  test('a folder taken away under it is made again, not thrown', () async {
    await inbox.writeSnapshot(of(1));
    dir.deleteSync(recursive: true);
    await inbox.writeSnapshot(of(2));
    expect(inbox.readSnapshot()?.titles.single.count, 2);
    // Recreated for the tearDown.
    expect(dir.existsSync(), isTrue);
  });
}
