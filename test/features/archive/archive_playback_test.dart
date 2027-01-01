// A film of the Internet Archive reaches the player through RangeRelay. Over
// the player's own single connection its index alone takes longer than a start
// may, so losing any of this wiring brings back films that never begin.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/archive/data/archive_bridge.dart';

void main() {
  const film = 'https://archive.org/download/ThePhantomoftheOpera/Phantom.mp4';

  test('only this source and only its films are read in pieces', () {
    expect(ArchiveBridge.isFilm('ia:archive', film), isTrue);
    expect(ArchiveBridge.isFilm('cs:other', film), isFalse);
    expect(
      ArchiveBridge.isFilm('ia:archive', 'https://cdn.test/download/x.mp4'),
      isFalse,
    );
    expect(ArchiveBridge.isFilm('ia:archive', '/storage/film.mp4'), isFalse);
  });

  group('the player', () {
    String page(String part) => File(
      'lib/features/detail/presentation/pages/player_page$part.dart',
    ).readAsStringSync();
    final media = page('.media');

    test('opens the film through the relay, and waits longer for it', () {
      expect(media, contains('await _maybeReadInPieces(url, headers)'));
      expect(media, contains('getIt<RangeRelay>().register('));
      expect(media, contains('relayed: relayed != null,'));
    });

    test('hands the address of the film to everyone outside the app', () {
      String body(String source, String name) {
        final from = source.indexOf(name);
        expect(from, greaterThan(-1), reason: name);
        return source.substring(from, from + 400);
      }

      expect(
        body(page('.panels'), 'Future<void> _handOffToExternalPlayer()'),
        contains('final url = _publicUrl;'),
      );
      expect(page('.cast'), isNot(contains('_videoUrl')));
      expect(page('.cast'), contains('_publicUrl'));
      expect(page('.controls'), contains('Uri.parse(_publicUrl!)'));
    });

    test('does not fetch the preview grid from it', () {
      final from = media.indexOf('void _schedulePreviewWarm(');
      expect(
        media.substring(from, from + 250),
        contains('if (_relayedUrl != null && !_playsDownload) return;'),
      );
    });
  });
}
