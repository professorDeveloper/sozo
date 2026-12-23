/// How a score out of ten is written.
///
/// Ratings arrive as decimals — TMDB's 8.4, Jellyfin's community 7.3 — and the
/// app used to hold them in an `int`, so 8.4 and 8.0 both became "8". On a row
/// called "Top Rated" that difference is the whole point of the row, so the
/// decimal is kept and only dropped when there is nothing after the point.
///
/// Returns null when there is no score to show, so a caller can leave the pill
/// out entirely rather than render "0/10" or "null".
String? ratingText(double? rating) {
  if (rating == null || !rating.isFinite || rating <= 0) return null;
  final rounded = (rating * 10).round() / 10;
  if (rounded == rounded.roundToDouble()) {
    return rounded.toStringAsFixed(0);
  }
  return rounded.toStringAsFixed(1);
}

/// [ratingText] with the denominator the UI shows beside it.
String? ratingOutOfTen(double? rating) {
  final text = ratingText(rating);
  return text == null ? null : '$text/10';
}
