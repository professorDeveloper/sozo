import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:soplay/core/network/private_address.dart';
import 'package:soplay/features/stremio/domain/stremio_error.dart';

abstract final class StremioUrls {
  static const String _manifest = '/manifest.json';

  /// The manifest address behind whatever was pasted: the manifest itself, the
  /// addon's base or `/configure` page, a `stremio://` link, or a Stremio web
  /// link that carries one of those.
  static String manifestUrl(String input) {
    var text = input.trim();
    if (text.length > 1 && '"\'<'.contains(text[0])) {
      text = text.substring(1, text.length - 1).trim();
    }
    if (text.isEmpty || text.contains(RegExp(r'\s'))) {
      throw const StremioException(StremioErrorKind.invalidUrl);
    }
    final nested = RegExp(
      r'[?&#](?:addon|addonOpen|url)=(https?%3A[^&]+)',
      caseSensitive: false,
    ).firstMatch(text);
    if (nested != null) text = _decode(nested.group(1)!) ?? text;

    if (text.toLowerCase().startsWith('stremio://')) {
      text = text.substring('stremio://'.length);
    }
    if (!text.contains('://')) {
      // A LAN addon is served over plain http, everything else over https.
      final probe = Uri.tryParse('http://$text');
      if (probe == null) {
        throw const StremioException(StremioErrorKind.invalidUrl);
      }
      final local = PrivateAddress.isObviouslyPrivate(probe);
      if (!local && !probe.host.contains('.')) {
        throw const StremioException(StremioErrorKind.invalidUrl);
      }
      text = '${local ? 'http' : 'https'}://$text';
    }

    final uri = Uri.tryParse(text);
    if (uri == null ||
        uri.host.isEmpty ||
        !(uri.isScheme('https') || uri.isScheme('http'))) {
      throw const StremioException(StremioErrorKind.invalidUrl);
    }
    if (!isAllowed(uri)) {
      throw const StremioException(StremioErrorKind.insecure);
    }

    var path = uri.path.replaceFirst(RegExp(r'/+$'), '');
    for (final tail in [_manifest, '/configure']) {
      if (path.endsWith(tail)) {
        path = path.substring(0, path.length - tail.length);
        break;
      }
    }
    return Uri(
      scheme: uri.scheme,
      userInfo: uri.userInfo,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: '$path$_manifest',
      query: uri.hasQuery && uri.query.isNotEmpty ? uri.query : null,
    ).toString();
  }

  /// https anywhere; plain http only inside the home network.
  static bool isAllowed(Uri uri) =>
      uri.isScheme('https') ||
      uri.isScheme('http') && PrivateAddress.isObviouslyPrivate(uri);

  /// `/{resource}/{type}/{id}[/{extra}].json` next to the manifest.
  static Uri resource(
    String manifestUrl,
    String resource,
    String type,
    String id, [
    Map<String, String> extra = const {},
  ]) {
    final q = Uri.encodeComponent;
    final args = [
      for (final e in extra.entries) '${q(e.key)}=${q(e.value)}',
    ].join('&');
    final path =
        '/$resource/${q(type)}/${q(id)}${args.isEmpty ? '' : '/$args'}.json';
    return Uri.parse(manifestUrl.replaceFirst(_manifest, path));
  }

  static Uri configure(String manifestUrl) =>
      Uri.parse(manifestUrl.replaceFirst(_manifest, '/configure'));

  static bool isPrivate(String manifestUrl) {
    final uri = Uri.tryParse(manifestUrl);
    if (uri == null) return true;
    return uri.path != _manifest || uri.hasQuery || uri.userInfo.isNotEmpty;
  }

  /// The addon's folder on its server: empty, or `/abc` for `/abc/manifest.json`.
  static String basePath(String manifestUrl) {
    final path = Uri.tryParse(manifestUrl)?.path ?? '';
    return path.endsWith(_manifest)
        ? path.substring(0, path.length - _manifest.length)
        : path;
  }

  /// [basePath] with the server in front, as it reads inside another link.
  static String folder(String manifestUrl) =>
      '${Uri.tryParse(manifestUrl)?.authority ?? ''}${basePath(manifestUrl)}';

  static List<String> _segments(String manifestUrl) => [
    for (final s in basePath(manifestUrl).split('/'))
      if (s.isNotEmpty) s,
  ];

  /// The parts of a private address to look for in text that leaves the
  /// device: the folder on its host, and anything in it that reads as a key or
  /// as settings, which addons repeat inside their stream links.
  static List<String> privateParts(String manifestUrl) {
    final uri = Uri.tryParse(manifestUrl);
    if (uri == null || !isPrivate(manifestUrl)) return const [];
    return {
      if (basePath(manifestUrl).isNotEmpty) folder(manifestUrl),
      for (final s in _segments(manifestUrl))
        if (looksSecret(s)) ...[s, ?_decode(s), Uri.encodeComponent(s)],
      if (uri.query.length >= 4) uri.query,
      if (uri.userInfo.isNotEmpty) uri.userInfo,
    }.toList();
  }

  /// "public-catalog" is a folder name; "eyJhbGciOi", "a1b2c3d4e5" and
  /// "sort=size|key=1" are somebody's settings.
  @visibleForTesting
  static bool looksSecret(String segment) =>
      segment.length >= 8 &&
      !RegExp(r'^[a-z]+(?:[-_.][a-z]+)*$').hasMatch(segment);

  /// The addon's id in Sozo, safe inside a provider id and a storage key.
  static String addonId(String manifestId, String manifestUrl) {
    final leaks = _segments(
      manifestUrl,
    ).any((s) => s.length > 2 && manifestId.contains(s));
    final id = manifestId.replaceAll(RegExp('[^A-Za-z0-9._-]+'), '-');
    if (!leaks && id.isNotEmpty && id != '-' && id.length <= 80) return id;
    return sha1.convert(utf8.encode(manifestId)).toString().substring(0, 16);
  }
}

/// Which title, or which video of it, a saved row points at. It never holds an
/// address, only the addon protocol's own ids.
class StremioRef {
  const StremioRef(this.type, this.metaId, [this.videoId]);

  final String type;
  final String metaId;
  final String? videoId;

  /// What the stream resource is asked for. A film's one video is the film.
  String get streamId => videoId ?? metaId;

  String encode() =>
      [type, metaId, ?videoId].map(Uri.encodeComponent).join('/');

  static StremioRef? parse(String raw) {
    final parts = raw.split('/');
    if (parts.length < 2 || parts.length > 3) return null;
    final decoded = [for (final p in parts) ?_decode(p)];
    if (decoded.length != parts.length || decoded.any((p) => p.isEmpty)) {
      return null;
    }
    return StremioRef(
      decoded[0],
      decoded[1],
      decoded.length == 3 ? decoded[2] : null,
    );
  }
}

String? _decode(String text) {
  try {
    return Uri.decodeComponent(text);
  } catch (_) {
    return null;
  }
}
