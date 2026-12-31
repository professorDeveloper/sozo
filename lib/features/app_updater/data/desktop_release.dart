import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/network/external_dio.dart';
import 'package:url_launcher/url_launcher.dart';

/// Whether a newer Sozo for this computer has been published.
///
/// The server's app-version route counts Android builds, so a computer asks
/// where its own downloads are published. It is told, never served: the page
/// opens in the browser and nothing is fetched or run from here.
class DesktopRelease {
  const DesktopRelease({required this.version, required this.page});

  final String version;
  final Uri page;

  static final ValueNotifier<DesktopRelease?> newer = ValueNotifier(null);

  static const String _latest =
      'https://api.github.com/repos/professorDeveloper/sozo/releases/latest';

  /// Asks once. Any failure is silence: there is nothing the viewer could do
  /// about it.
  static Future<void> check({Dio? dio, String? running}) async {
    if (kStoreEdition) return;
    try {
      final answer = await (dio ?? ExternalDio.instance).get<Object?>(_latest);
      newer.value = read(
        answer.data,
        running: running ?? (await PackageInfo.fromPlatform()).version,
        platform: defaultTargetPlatform,
      );
    } catch (_) {}
  }

  /// What [answer] offers to version [running] on [platform], or null. A
  /// release without a file for this system is not one for this computer.
  static DesktopRelease? read(
    Object? answer, {
    required String running,
    required TargetPlatform platform,
  }) {
    if (answer is! Map || answer['draft'] == true) return null;
    if (answer['prerelease'] == true) return null;
    final (tag, link) = (answer['tag_name'], answer['html_url']);
    if (tag is! String || link is! String) return null;
    final page = Uri.tryParse(link);
    if (page == null || !link.startsWith('${AppConstants.sozoRepoUrl}/')) {
      return null;
    }
    final (offered, mine) = (_parts(tag), _parts(running));
    if (offered == null || mine == null || !_isAfter(offered, mine)) {
      return null;
    }
    final system = switch (platform) {
      TargetPlatform.windows => 'windows',
      TargetPlatform.macOS => 'macos',
      TargetPlatform.linux => 'linux',
      _ => null,
    };
    final files = answer['assets'];
    if (system == null ||
        files is! List ||
        !files.any(
          (f) => '${f is Map ? f['name'] : ''}'.toLowerCase().contains(system),
        )) {
      return null;
    }
    return DesktopRelease(version: offered.join('.'), page: page);
  }

  static List<int>? _parts(String version) {
    final numbers = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)').firstMatch(version);
    if (numbers == null) return null;
    return [for (var i = 1; i <= 3; i++) int.parse(numbers.group(i)!)];
  }

  static bool _isAfter(List<int> a, List<int> b) {
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i] > b[i];
    }
    return false;
  }

  Future<void> open() async {
    try {
      await launchUrl(page, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
}
