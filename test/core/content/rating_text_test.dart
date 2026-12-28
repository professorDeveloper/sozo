import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/content/rating_text.dart';

void main() {
  group('ratingText', () {
    test('keeps the decimal that an int field used to drop', () {
      // The whole reason the field was widened: on a row called "Top Rated"
      // these three were all "8" before.
      expect(ratingText(8.4), '8.4');
      expect(ratingText(8.9), '8.9');
      expect(ratingText(8.0), '8');
    });

    test('drops a trailing zero rather than writing 8.0', () {
      expect(ratingText(7), '7');
      expect(ratingText(10), '10');
    });

    test('rounds to one decimal instead of printing the full double', () {
      expect(ratingText(7.349), '7.3');
      expect(ratingText(7.35), '7.4');
      // 6.9999 reads as 7, not as "7.0".
      expect(ratingText(6.9999), '7');
    });

    test('absent, zero and negative scores show nothing at all', () {
      // A pill reading "0/10" is worse than no pill: it claims the crowd
      // scored it zero when nobody scored it.
      expect(ratingText(null), isNull);
      expect(ratingText(0), isNull);
      expect(ratingText(-1), isNull);
    });

    test('a non-finite score is absent, not rendered as NaN', () {
      expect(ratingText(double.nan), isNull);
      expect(ratingText(double.infinity), isNull);
    });
  });

  group('ratingOutOfTen', () {
    test('adds the denominator the rows show', () {
      expect(ratingOutOfTen(8.4), '8.4/10');
      expect(ratingOutOfTen(9), '9/10');
    });

    test('stays absent when there is no score', () {
      expect(ratingOutOfTen(null), isNull);
      expect(ratingOutOfTen(0), isNull);
    });
  });
}
