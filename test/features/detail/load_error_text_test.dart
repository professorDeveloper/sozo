// What a failed load says: a key for the kinds that have one, and a source's
// own words for the rest. Without a locale `tr` hands the key back.
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/presentation/widgets/load_error_text.dart';

void main() {
  test('a key is looked up', () {
    expect(loadErrorText('catalogue.no_source'), 'catalogue.no_source');
    expect(loadErrorText(''), 'errors.unknown');
  });

  test('a lost connection is said as one', () {
    for (final raw in [
      'SocketException: Failed host lookup: src.test',
      'The connection errored: Connection reset by peer',
    ]) {
      expect(loadErrorText(raw), 'errors.network', reason: raw);
    }
    expect(
      loadErrorText(
        'The request connection took longer than 0:00:15.000000 and it was '
        'aborted.',
      ),
      'errors.timeout',
    );
    expect(
      loadErrorText('TimeoutException after 0:00:20.000000'),
      'errors.timeout',
    );
  });

  test("a source's own words are left alone", () {
    expect(loadErrorText('This title was removed.'), 'This title was removed.');
    expect(
      loadErrorText('Failed to bypass Cloudflare'),
      'Failed to bypass Cloudflare',
    );
  });
}
