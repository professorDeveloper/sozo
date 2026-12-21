import 'package:soplay/core/js/js_value.dart';
import 'package:soplay/features/stremio/domain/stremio_manifest.dart';
import 'package:soplay/features/stremio/domain/stremio_urls.dart';

/// An addon the person added. [id] comes from the manifest, never from the
/// address, so history and My List keep working after the addon is configured
/// again or added on another phone.
class StremioAddon {
  const StremioAddon({
    required this.id,
    required this.manifestUrl,
    required this.manifest,
    this.enabled = true,
  });

  final String id;

  /// Private: a configured addon carries the person's settings here.
  final String manifestUrl;
  final StremioManifest manifest;
  final bool enabled;

  static const String prefix = 'st:';

  String get providerId => '$prefix$id';
  String get name => manifest.name;
  String get host => Uri.tryParse(manifestUrl)?.host ?? '';

  /// Whether the address says more than which server to ask.
  bool get isPrivate => StremioUrls.isPrivate(manifestUrl);

  /// Whether [url], a poster the addon sent, repeats the private part of its
  /// address. Posters are saved in history and My List, which sync.
  bool exposes(String url) {
    if (!isPrivate) return false;
    final folder = StremioUrls.folder(manifestUrl);
    return StremioUrls.privateParts(
      manifestUrl,
    ).any((p) => url.contains(p) && (manifest.configurable || p != folder));
  }

  StremioAddon copyWith({
    String? manifestUrl,
    StremioManifest? manifest,
    bool? enabled,
  }) => StremioAddon(
    id: id,
    manifestUrl: manifestUrl ?? this.manifestUrl,
    manifest: manifest ?? this.manifest,
    enabled: enabled ?? this.enabled,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'url': manifestUrl,
    'enabled': enabled,
    'manifest': manifest.toJson(),
  };

  static StremioAddon? fromJson(Object? raw) {
    final json = jsonMap(raw);
    final id = jsonText(json?['id']);
    final url = jsonText(json?['url']);
    if (json == null || id == null || url == null) return null;
    try {
      return StremioAddon(
        id: id,
        manifestUrl: url,
        manifest: StremioManifest.parse(json['manifest']),
        enabled: json['enabled'] != false,
      );
    } catch (_) {
      return null;
    }
  }
}
