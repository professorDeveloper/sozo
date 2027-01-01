import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/archive/domain/archive_posters.dart';

void main() {
  test('every poster is in the app and has its source written down', () {
    final credits = File('assets/posters/CREDITS.md').readAsStringSync();
    for (final identifier in ArchivePosters.identifiers) {
      final asset = ArchivePosters.assetFor(identifier)!;
      expect(File(asset).existsSync(), isTrue, reason: asset);
      expect(credits, contains('`${asset.split('/').last}`'));
    }
  });
}
