import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/format/duration_text.dart';
import 'package:soplay/core/format/episode_place.dart';
import 'package:soplay/features/detail/domain/main_action.dart';
import 'package:soplay/features/detail/presentation/widgets/main_action_text.dart';

void _speak(String language) => Localization.load(
  Locale(language),
  translations: Translations(
    jsonDecode(File('assets/translations/$language.json').readAsStringSync())
        as Map<String, dynamic>,
  ),
);

void main() {
  test('a duration is in the viewer\'s language', () {
    const long = Duration(hours: 1, minutes: 12);
    _speak('en');
    expect(durationText(long), '1h 12m');
    expect(durationText(const Duration(minutes: 23, seconds: 5)), '24m');
    _speak('uz');
    expect(durationText(long), '1 soat 12 daqiqa');
    _speak('ru');
    expect(durationText(long), '1 ч 12 мин');
  });

  test('a round hour has no empty minutes after it', () {
    const two = Duration(hours: 2);
    _speak('en');
    expect(durationText(two), '2h');
    _speak('uz');
    expect(durationText(two), '2 soat');
    _speak('ru');
    expect(durationText(two), '2 ч');
  });

  test('a length a source wrote is read, whatever its form', () {
    _speak('uz');
    expect(lengthText('1h 46m'), '1 soat 46 daqiqa');
    expect(lengthText('106 min'), '1 soat 46 daqiqa');
    expect(lengthText('2h'), '2 soat');
    expect(lengthText(' feature length '), 'feature length');
    expect(lengthText(''), '');
  });

  test('so is a place in a run with seasons', () {
    _speak('en');
    expect(episodePlaceText('S2 E5'), 'S2 · E5');
    _speak('uz');
    expect(episodePlaceText('S2 E5'), '2-fasl · 5-qism');
    expect(episodePlaceText('OVA'), 'OVA');
  });

  test('only a plain chapter name is a number', () {
    expect(plainChapterNumber('Chapter 34'), '34');
    expect(plainChapterNumber('Ch. 34.5'), '34.5');
    expect(plainChapterNumber('34: Rain'), '34');
    expect(plainChapterNumber('Vol. 2 Ch. 13'), isNull);
    expect(plainChapterNumber('Extra 2'), isNull);
    expect(plainChapterNumber('100 days later'), isNull);
  });

  test('the main button says what it does', () {
    _speak('uz');
    String say(MainActionKind kind, {bool reader = false, String? place}) =>
        MainAction(kind, reader: reader, episode: 12, place: place).label;
    expect(say(MainActionKind.start), "Ko'rish");
    expect(say(MainActionKind.again), "Qayta ko'rish");
    expect(
      say(MainActionKind.resume, place: 'S2 E5'),
      'Davom etish · 2-fasl · 5-qism',
    );
    expect(
      say(MainActionKind.resume, reader: true, place: 'Chapter 12'),
      'Davom etish · 12-bob',
    );
    expect(
      say(MainActionKind.resume, reader: true, place: 'Vol. 2 Ch. 1'),
      'Davom etish · Vol. 2 Ch. 1',
    );
    expect(say(MainActionKind.next, reader: true), 'Keyingi bob');
    expect(say(MainActionKind.again, reader: true), "Qayta o'qish");
  });
}
