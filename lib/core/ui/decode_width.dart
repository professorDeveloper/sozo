import 'dart:math' as math;

/// How wide to decode an image for a slot that is [logicalWidth] wide.
///
/// Two separate mistakes this exists to prevent, both of which cost most on
/// the machines least able to pay.
///
/// **Decoding at the published size.** A poster is served at whatever width the
/// catalogue publishes — commonly 500 px, sometimes far more — and a home tile
/// is about 152 logical points wide. Decoded whole, that one tile holds a
/// bitmap many times the size it will ever draw, and the cost is paid per tile
/// on a screen that holds forty of them. Passing a decode width hands the
/// resize to the codec, which does it once, instead of to the GPU, which does
/// it on every frame.
///
/// **Taking the width straight from the layout.** A `LayoutBuilder` width
/// changes continuously while a desktop window is dragged, and the decode width
/// is part of the image cache's key — so a drag mints a new key, and a new full
/// decode, on every frame. Rounding UP to a fixed step means a drag crosses a
/// key boundary a handful of times instead of sixty times a second, and the
/// cached entry survives the drag.
///
/// Rounding up rather than down: a tile is never decoded smaller than it draws,
/// so this cannot soften an image. The step is in device pixels, so the same
/// logical width on a 1x and a 2x screen still gets the detail it needs.
const int decodeWidthStep = 64;

/// The widest any single image is decoded, in device pixels. A full-screen
/// backdrop on a 4K display genuinely wants its pixels; a tile never does, and
/// without a ceiling one oversized source can take the image cache's whole
/// budget by itself.
const int maxDecodeWidth = 2048;

/// Returns null when the width is not yet known — an unbounded constraint, or a
/// slot that has not been laid out — in which case the caller should leave the
/// decode size unset rather than guess at one.
int? decodeWidthFor(double logicalWidth, double devicePixelRatio) {
  if (!logicalWidth.isFinite || logicalWidth <= 0) return null;
  final dpr = devicePixelRatio.isFinite && devicePixelRatio > 0
      ? devicePixelRatio
      : 1.0;
  final device = logicalWidth * dpr;
  if (!device.isFinite || device <= 0) return null;
  final stepped = (device / decodeWidthStep).ceil() * decodeWidthStep;
  return math.min(stepped, maxDecodeWidth);
}
