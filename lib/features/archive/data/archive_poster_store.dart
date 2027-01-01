import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:soplay/features/archive/domain/archive_posters.dart';

/// Keeps the bundled posters in the picture cache under the address the Archive
/// gives its own frame, so every screen, My List and the history show them
/// without knowing. A title saved on the account still carries an address other
/// devices can open.
abstract final class ArchivePosterStore {
  static const Duration _kept = Duration(days: 3650);

  static Future<void>? _placed;

  static Future<void> place(String Function(String identifier) address) =>
      _placed ??= _place(address);

  static Future<void> _place(String Function(String identifier) address) async {
    final cache = DefaultCacheManager();
    final stillOurs = DateTime.now().add(_kept ~/ 2);
    await Future.wait([
      for (final identifier in ArchivePosters.identifiers)
        () async {
          try {
            final url = address(identifier);
            final now = await cache.getFileFromCache(url);
            if (now != null && now.validTill.isAfter(stillOurs)) return;
            final poster = await rootBundle.load(
              ArchivePosters.assetFor(identifier)!,
            );
            await cache.putFile(
              url,
              poster.buffer.asUint8List(
                poster.offsetInBytes,
                poster.lengthInBytes,
              ),
              maxAge: _kept,
              fileExtension: 'webp',
            );
          } catch (e) {
            debugPrint('[archive] poster of $identifier not placed: $e');
          }
        }(),
    ]);
  }
}
