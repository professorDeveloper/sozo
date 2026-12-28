import 'package:flutter/foundation.dart';
import 'package:soplay/core/js/js_value.dart';
import 'package:soplay/core/player/media_controller.dart'
    show nativeLanguageName;
import 'package:soplay/features/detail/domain/entities/external_links.dart';

enum StremioStreamKind { direct, youtube, torrent, external }

/// One entry of a `streams` answer that Sozo knows what to do with.
@immutable
class StremioStream {
  const StremioStream._({
    required this.kind,
    required this.target,
    this.name = '',
    this.details = '',
    this.headers = const {},
    this.trackers = const [],
    this.filename,
    this.sizeBytes,
    this.videoHash,
    this.notWebReady = false,
    this.subtitles = const [],
  });

  final StremioStreamKind kind;

  /// An address, a YouTube id or an info hash, by [kind].
  final String target;
  final String name;
  final String details;
  final Map<String, String> headers;
  final List<String> trackers;
  final String? filename;
  final int? sizeBytes;
  final String? videoHash;
  final bool notWebReady;
  final List<Map<String, dynamic>> subtitles;

  String get _text => '$name\n$details\n${filename ?? ''}';

  static final RegExp _http = RegExp('^https?://', caseSensitive: false);
  static final RegExp _youtubeLink = RegExp(
    r'^https?://(?:www\.|m\.)?(?:youtube\.com/watch\?(?:.*&)?v=|youtu\.be/)([\w-]{11})',
    caseSensitive: false,
  );
  static final RegExp _infoHash = RegExp(
    r'^(?:[0-9a-f]{40}|[a-z2-7]{32})$',
    caseSensitive: false,
  );

  /// Null for what Sozo cannot open at all: usenet, archives, rtmp, a link
  /// into the Stremio app.
  static StremioStream? parse(Map<String, dynamic> json) {
    final hints = jsonMap(json['behaviorHints']) ?? const {};
    final name = jsonText(json['name']) ?? '';
    final details =
        jsonText(json['description']) ?? jsonText(json['title']) ?? '';

    StremioStream build(StremioStreamKind kind, String target) =>
        StremioStream._(
          kind: kind,
          target: target,
          name: name,
          details: details,
          headers: _headers(
            jsonMap(hints['proxyHeaders'])?['request'] ?? hints['headers'],
          ),
          trackers: [
            for (final s in json['sources'] is List ? json['sources'] : [])
              if (s is String && s.startsWith('tracker:')) s.substring(8),
          ],
          filename: jsonText(hints['filename']) ?? _filenameIn(details),
          sizeBytes: jsonInt(hints['videoSize']) ?? _sizeIn('$name\n$details'),
          videoHash: jsonText(hints['videoHash']),
          notWebReady: hints['notWebReady'] == true,
          subtitles: jsonMaps(json['subtitles']),
        );

    final url = jsonText(json['url']);
    if (url != null) {
      final youtube = _youtubeLink.firstMatch(url)?.group(1);
      if (youtube != null) return build(StremioStreamKind.youtube, youtube);
      if (_http.hasMatch(url)) return build(StremioStreamKind.direct, url);
      if (url.toLowerCase().startsWith('magnet:')) {
        return build(StremioStreamKind.torrent, url);
      }
    }
    final yt = jsonText(json['ytId']);
    if (yt != null) return build(StremioStreamKind.youtube, yt);
    final hash = jsonText(json['infoHash']);
    if (hash != null && _infoHash.hasMatch(hash)) {
      return build(StremioStreamKind.torrent, hash.toLowerCase());
    }
    final external = jsonText(json['externalUrl']);
    if (external != null && _http.hasMatch(external)) {
      return build(StremioStreamKind.external, external);
    }
    return null;
  }

  static Map<String, String> _headers(Object? raw) => {
    if (raw is Map)
      for (final e in raw.entries)
        if (e.key is String && (e.value is String || e.value is num))
          e.key as String: '${e.value}',
  };

  static String? _filenameIn(String text) {
    for (final line in text.split('\n')) {
      final m = RegExp(
        r'([^/\\]+\.(?:mkv|mp4|avi|m4v|webm|ts|mov))\s*$',
        caseSensitive: false,
      ).firstMatch(line.trim());
      if (m != null) return m.group(1)!.trim();
    }
    return null;
  }

  static int? _sizeIn(String text) {
    final m = RegExp(
      r'(\d+(?:[.,]\d+)?)\s*(GB|GiB|MB|MiB)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (m == null) return null;
    final n = double.tryParse(m.group(1)!.replaceAll(',', '.'));
    if (n == null) return null;
    final unit = m.group(2)!.toLowerCase().startsWith('g')
        ? 1024 * 1024 * 1024
        : 1024 * 1024;
    return (n * unit).round();
  }

  /// `hls`, `dash`, `mkv`, `mp4`… or null when nothing says.
  String? get container {
    String? of(String? path) {
      final m = RegExp(
        r'\.(m3u8|mpd|mkv|webm|avi|mp4|m4v|mov|ts)$',
        caseSensitive: false,
      ).firstMatch(path ?? '');
      return switch (m?.group(1)?.toLowerCase()) {
        null => null,
        'm3u8' => 'hls',
        'mpd' => 'dash',
        // Neither opens in AVPlayer, and `mkv` is how the app says that.
        'mkv' || 'avi' || 'webm' => 'mkv',
        _ => 'mp4',
      };
    }

    final path = kind == StremioStreamKind.direct
        ? Uri.tryParse(target)?.path
        : null;
    final own = of(path);
    if (own == 'hls' || own == 'dash') return own;
    return of(filename) ??
        own ??
        (RegExp(r'\bmkv\b', caseSensitive: false).hasMatch(_text)
            ? 'mkv'
            : null);
  }

  int? get height {
    final t = _text;
    bool has(String pattern) => RegExp(
      '(?<![a-z0-9])(?:$pattern)(?![a-z0-9])',
      caseSensitive: false,
    ).hasMatch(t);
    if (has('2160p?|4k|uhd')) return 2160;
    if (has('1440p')) return 1440;
    if (has('1080p|fhd')) return 1080;
    if (has('720p')) return 720;
    if (has('576p')) return 576;
    if (has('480p')) return 480;
    if (has('360p')) return 360;
    return null;
  }

  String? get codec {
    final t = _text.toLowerCase();
    if (RegExp(r'\b(?:x265|h\.?265|hevc)\b').hasMatch(t)) return 'h265';
    if (RegExp(r'\bav1\b').hasMatch(t)) return 'av1';
    if (RegExp(r'\b(?:x264|h\.?264|avc)\b').hasMatch(t)) return 'h264';
    return null;
  }

  String? get hdr {
    final t = _text.toLowerCase();
    if (RegExp(r'\b(?:dv|dovi|dolby[ .]?vision)\b').hasMatch(t)) return 'dv';
    if (RegExp(r'\bhdr(?:10)?\b').hasMatch(t)) return 'hdr10';
    return null;
  }

  bool get atmos => RegExp(r'\batmos\b', caseSensitive: false).hasMatch(_text);

  /// Which server inside the addon: what is left of the stream's name once
  /// the addon's own name and the words about quality are out of it.
  String serverHint(String addonName) {
    var s = name.split('\n').first;
    if (addonName.isNotEmpty) {
      s = s.replaceAll(
        RegExp(RegExp.escape(addonName), caseSensitive: false),
        ' ',
      );
    }
    s = s
        .replaceAll(
          RegExp(
            r'(?<![a-z0-9])(?:\d{3,4}p|4k|8k|uhd|fhd|qhd|hdr10\+?|hdr|dv|x26[45]|h\.?26[45]|hevc|av1|hd|sd|auto|hls|mp4|mkv|\d+(?:[.,]\d+)?\s*[gm]i?b)(?![a-z0-9])',
            caseSensitive: false,
          ),
          ' ',
        )
        // Separators and pictures: the player splits a label on the first.
        .replaceAll(RegExp(r'[^\p{L}\p{N}.+&!?#-]+', unicode: true), ' ')
        .replaceAll(RegExp(r'\s-+\s|^[\s.+#-]+|[\s.+#-]+$'), ' ')
        .trim();
    return s.length <= 28 ? s : s.substring(0, 28).trimRight();
  }

  /// The row the player and the downloader read.
  Map<String, dynamic> toSource(
    String addonName, {
    required String url,
    String? type,
  }) {
    final h = height;
    final hint = serverHint(addonName);
    final size = sizeBytes;
    return {
      'quality': [
        addonName.replaceAll(RegExp(r'\s*[·•|:]\s*'), ' ').trim(),
        if (hint.isNotEmpty) hint,
        if (h != null) '${h}p',
      ].join(' · '),
      'videoUrl': url,
      'type': ?type,
      'height': ?h,
      'codec': ?codec,
      'hdr': ?hdr,
      if (atmos) 'atmos': true,
      'sizeBytes': ?size,
      'accessible': true,
      'isDefault': false,
      if (headers.isNotEmpty) 'headers': headers,
      'rawLabel': _oneLine('$name · $details'),
      'warnings': [
        if (hdr == 'dv') 'dolby-vision',
        if (atmos) 'atmos-audio',
        if (h == 2160) '4k',
        if (size != null && size > 8 * 1024 * 1024 * 1024) 'large-file',
      ],
    };
  }

  static String _oneLine(String text) {
    final s = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.length <= 160 ? s : s.substring(0, 160);
  }

  String get magnet {
    if (target.startsWith('magnet:')) return target;
    final q = Uri.encodeQueryComponent;
    return [
      'magnet:?xt=urn:btih:$target',
      if (filename != null) 'dn=${q(filename!)}',
      for (final t in trackers.take(20)) 'tr=${q(t)}',
    ].join('&');
  }

  /// Where to watch it outside the app; null when there is no such page.
  ExternalLink? toExternalLink(String addonName) => switch (kind) {
    StremioStreamKind.external => ExternalLink(
      label: name.isEmpty ? addonName : _oneLine(name),
      detail: _oneLine(details),
      url: target,
    ),
    StremioStreamKind.youtube => ExternalLink(
      label: 'YouTube',
      detail: _oneLine('$name $details'),
      url: 'https://www.youtube.com/watch?v=$target',
    ),
    _ => null,
  };
}

/// Subtitle tracks from one or more addons as the player's own list: native
/// language names, a few per language, each file once.
List<Map<String, dynamic>> stremioSubtitles(
  Iterable<Map<String, dynamic>> tracks, {
  int perLanguage = 5,
}) {
  final seen = <String>{};
  final count = <String, int>{};
  final out = <Map<String, dynamic>>[];
  for (final t in tracks) {
    final url = jsonText(t['url']);
    if (url == null || !StremioStream._http.hasMatch(url) || !seen.add(url)) {
      continue;
    }
    final lang =
        nativeLanguageName(jsonText(t['lang'])) ?? jsonText(t['label']);
    if (lang == null) continue;
    final n = count[lang] = (count[lang] ?? 0) + 1;
    if (n > perLanguage) continue;
    final own = jsonText(t['label']);
    out.add({
      'label': own != null && own != lang
          ? '$lang · ${StremioStream._oneLine(own)}'
          : n == 1
          ? lang
          : '$lang · $n',
      'file': url,
    });
  }
  return out;
}
