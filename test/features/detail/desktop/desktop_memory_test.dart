import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/playback/desktop_memory.dart';

void main() {
  test('one language, however the source writes it', () {
    for (final label in ['rus', 'ru-RU', 'Русский', 'Russian']) {
      expect(DesktopMemory.languageKey(label), 'ru', reason: label);
    }
    expect(DesktopMemory.languageKey(null, 'English 5.1'), 'en');
    expect(DesktopMemory.languageKey(null, ' '), isNull);
  });

  test('a picked height becomes the nearest standing setting below it', () {
    expect(DesktopMemory.standingQuality(0), 0);
    expect(DesktopMemory.standingQuality(720), 720);
    expect(DesktopMemory.standingQuality(1440), 1080);
    expect(DesktopMemory.standingQuality(240), 360);
  });

  test('ten seconds in is the beginning, 42:10 is a place', () {
    expect(DesktopMemory.tellsResume(const Duration(seconds: 10)), isFalse);
    expect(
      DesktopMemory.tellsResume(const Duration(minutes: 42, seconds: 10)),
      isTrue,
    );
  });
}
