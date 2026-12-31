import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';

import 'package:soplay/core/network/image_headers.dart';
import 'package:soplay/core/ui/decode_width.dart';

/// The widest a card decodes its poster, in device pixels.
const int _widest = 1024;

/// [url] as something on screen has already decoded it, the sharpest first.
/// Null when nothing has: this never loads anything.
ImageProvider? posterInMemory(String url) {
  final cache = PaintingBinding.instance.imageCache;
  final whole = CachedNetworkImageProvider(
    url,
    headers: posterImageHeaders(url),
  );
  for (var w = _widest; w > 0; w -= decodeWidthStep) {
    final sized = ResizeImage(whole, width: w);
    Object? key;
    sized.obtainKey(ImageConfiguration.empty).then((k) => key = k);
    if (key == null) continue;
    final held = cache.statusForKey(key!);
    if (held.tracked && !held.pending) return sized;
  }
  return null;
}
