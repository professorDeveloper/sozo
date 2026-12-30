import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/format/film_length.dart';

void main() {
  test('reads the ways sources write a length', () {
    const lengths = {
      '2h 28m': 148,
      '2h28m': 148,
      '1h': 60,
      '148 min': 148,
      '148 min.': 148,
      '24 мин.': 24,
      '1 ч. 40 мин.': 100,
      '2 часа 5 минут': 125,
      '1 soat 45 daqiqa': 105,
      '100 daqiqa': 100,
      '2 hours, 5 minutes': 125,
      '02:28': 148,
      '1:45:30': 105,
    };
    for (final MapEntry(key: text, value: minutes) in lengths.entries) {
      expect(filmLength(text), Duration(minutes: minutes), reason: text);
    }
  });

  test('says nothing about a text it is not sure of', () {
    for (final text in [
      '',
      '148',
      '0 min',
      '45:00',
      '24 min per ep',
      '~2h',
      '12 episodes',
      'N/A',
    ]) {
      expect(filmLength(text), isNull, reason: text);
    }
  });
}
