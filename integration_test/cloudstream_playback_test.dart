// Walks every installed CloudStream source the way a viewer does: home, first
// title, its links. Prints one line per source. Run cloudstream_plugins_test
// first on the same install; needs a device and the network, not part of CI.
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:soplay/core/cloudstream/cloudstream_channel.dart';

const _only = String.fromEnvironment('CS_ONLY');

Future<String> _walk(String name) async {
  String short(Object? e) {
    final s = '$e'.replaceAll('\n', ' ');
    return s.substring(0, min(s.length, 130));
  }

  try {
    final home = await CloudStreamChannel.getMainPage(
      name,
    ).timeout(const Duration(seconds: 50));
    final sections = (home['sections'] as List? ?? const []);
    final rows = sections.length;
    Map? first = sections.isEmpty
        ? null
        : ((sections.first as Map)['items'] as List).first as Map;
    if (first == null) {
      final found = await CloudStreamChannel.search(
        name,
        'love',
      ).timeout(const Duration(seconds: 30));
      final items = found['items'] as List? ?? const [];
      if (items.isEmpty) {
        return 'HOME_FAIL ${short(home['error'] ?? found['error'] ?? 'empty')}';
      }
      first = items.first as Map;
    }
    final url = '${first['contentUrl']}';
    final detail = await CloudStreamChannel.load(
      name,
      url,
    ).timeout(const Duration(seconds: 45));
    final eps = detail['episodes'] as List? ?? const [];
    if (eps.isEmpty) {
      return 'DETAIL_FAIL rows=$rows ${short(detail['error'] ?? 'no episodes')}';
    }
    final links = await CloudStreamChannel.loadLinks(
      name,
      '${(eps.first as Map)['mediaRef']}',
    ).timeout(const Duration(seconds: 100));
    final n = (links['videoSources'] as List? ?? const []).length;
    return n > 0
        ? 'PLAY rows=$rows eps=${eps.length} links=$n'
        : 'LINK_FAIL rows=$rows eps=${eps.length} ${short(links['error'] ?? links.keys)}';
  } catch (e) {
    return 'THREW ${short(e)}';
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('sources answer', (tester) async {
    await tester.runAsync(() async {
      final all = await CloudStreamChannel.ensureLoaded();
      final wanted = _only.isEmpty ? null : _only.split(',').toSet();
      final queue = [
        for (final p in all.whereType<Map>())
          if (wanted == null || wanted.contains('${p['name']}')) '${p['name']}',
      ];
      debugPrint('CSWALK START ${queue.length}');
      Future<void> worker() async {
        while (queue.isNotEmpty) {
          final name = queue.removeAt(0);
          final at = DateTime.now();
          final verdict = await _walk(name);
          final s = DateTime.now().difference(at).inSeconds;
          debugPrint('CSWALK $name | ${s}s | $verdict');
        }
      }

      await Future.wait([for (var i = 0; i < 8; i++) worker()]);
      debugPrint('CSWALK DONE');
    });
  }, timeout: const Timeout(Duration(minutes: 40)));
}
