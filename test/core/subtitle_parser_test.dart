import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/subtitles/subtitle_parser.dart';

void main() {
  test('a large file reads the same beside the picture', () async {
    final cue = StringBuffer();
    for (var i = 0; i < 4000; i++) {
      final s = (i % 60).toString().padLeft(2, '0');
      final m = ((i ~/ 60) % 60).toString().padLeft(2, '0');
      final h = (i ~/ 3600).toString().padLeft(2, '0');
      cue.write('${i + 1}\n$h:$m:$s,000 --> $h:$m:$s,900\nLine $i\n\n');
    }
    final bytes = utf8.encode('$cue');
    expect(bytes.length, greaterThan(kSubtitleIsolateBytes));
    final beside = await parseSubtitleFile(bytes);
    final here = parseSubtitleBytes(bytes);
    expect(beside.isSuccess, isTrue);
    expect(beside.captions, hasLength(4000));
    expect(beside.captions.last.text, here.captions.last.text);
    expect(beside.captions.last.start, here.captions.last.start);
  });

  test('empty-bodied cue mid-file no longer truncates the rest', () {
    const srt =
        '1\n00:00:01,000 --> 00:00:02,000\nOne\n\n'
        '2\n00:00:03,000 --> 00:00:04,000\n\n'
        '3\n00:00:05,000 --> 00:00:06,000\nThree\n';
    final r = parseSubtitleText(srt);
    expect(r.isSuccess, true);
    expect(r.captions.map((c) => c.text).toList(), ['One', 'Three']);
  });

  test('double blank lines survive', () {
    const srt =
        '1\n00:00:01,000 --> 00:00:02,000\nOne\n\n\n'
        '2\n00:00:03,000 --> 00:00:04,000\nTwo\n\n\n'
        '3\n00:00:05,000 --> 00:00:06,000\nThree\n';
    expect(parseSubtitleText(srt).captions.length, 3);
  });

  test('single-digit hours and coordinate junk', () {
    const srt =
        '1\n0:00:01,000 --> 0:00:02,000  X1:100 X2:600 Y1:20 Y2:50\n'
        'Hello\n\n'
        '2\n0:00:03,5 --> 0:00:04,500\nWorld\n';
    final r = parseSubtitleText(srt);
    expect(r.captions.length, 2);
    expect(r.captions[0].start, const Duration(seconds: 1));
    expect(r.captions[1].start, const Duration(seconds: 3, milliseconds: 500));
  });

  test('cues come back sorted by start', () {
    const srt =
        '1\n00:00:09,000 --> 00:00:10,000\nLate\n\n'
        '2\n00:00:01,000 --> 00:00:02,000\nEarly\n';
    final r = parseSubtitleText(srt);
    expect(r.captions.first.text, 'Early');
  });

  test('CRLF tolerated', () {
    const srt = '1\r\n00:00:01,000 --> 00:00:02,000\r\nOne\r\n\r\n';
    expect(parseSubtitleText(srt).captions.length, 1);
  });

  test('cp1251 Cyrillic decodes to real text', () {
    final bytes = <int>[];
    bytes.addAll(utf8.encode('1\n00:00:01,000 --> 00:00:02,000\n'));
    // 'Привет' in cp1251.
    bytes.addAll([0xCF, 0xF0, 0xE8, 0xE2, 0xE5, 0xF2]);
    bytes.addAll(utf8.encode('\n\n'));
    final r = parseSubtitleBytes(bytes);
    expect(r.captions.single.text, 'Привет');
  });

  test('cp1256 Arabic is not read as Cyrillic', () {
    final bytes = <int>[];
    bytes.addAll(utf8.encode('1\n00:00:01,000 --> 00:00:02,000\n'));
    // 'لا أستطيع أن أصدق ما حدث هنا الليلة قبل الفجر' in cp1256. Every one of
    // these bytes is also a Cyrillic letter in cp1251, which is how an Arabic
    // subtitle used to arrive as Russian mojibake.
    bytes.addAll(const [
      0xE1, 0xC7, 0x20, 0xC3, 0xD3, 0xCA, 0xD8, 0xED, 0xDA, 0x20, 0xC3, //
      0xE4, 0x20, 0xC3, 0xD5, 0xCF, 0xDE, 0x20, 0xE3, 0xC7, 0x20, 0xCD,
      0xCF, 0xCB, 0x20, 0xE5, 0xE4, 0xC7, 0x20, 0xC7, 0xE1, 0xE1, 0xED,
      0xE1, 0xC9, 0x20, 0xDE, 0xC8, 0xE1, 0x20, 0xC7, 0xE1, 0xDD, 0xCC, 0xD1,
    ]);
    bytes.addAll(utf8.encode('\n\n'));
    expect(
      parseSubtitleBytes(bytes).captions.single.text,
      'لا أستطيع أن أصدق ما حدث هنا الليلة قبل الفجر',
    );
  });

  test('a long Cyrillic line is still cp1251, not Arabic', () {
    final bytes = <int>[];
    bytes.addAll(utf8.encode('1\n00:00:01,000 --> 00:00:02,000\n'));
    // 'Я не могу поверить в то, что случилось здесь этой ночью' in cp1251 —
    // long enough to reach the Arabic test, which must decline it.
    bytes.addAll(const [
      0xDF, 0x20, 0xED, 0xE5, 0x20, 0xEC, 0xEE, 0xE3, 0xF3, 0x20, 0xEF, //
      0xEE, 0xE2, 0xE5, 0xF0, 0xE8, 0xF2, 0xFC, 0x20, 0xE2, 0x20, 0xF2,
      0xEE, 0x2C, 0x20, 0xF7, 0xF2, 0xEE, 0x20, 0xF1, 0xEB, 0xF3, 0xF7,
      0xE8, 0xEB, 0xEE, 0xF1, 0xFC, 0x20, 0xE7, 0xE4, 0xE5, 0xF1, 0xFC,
      0x20, 0xFD, 0xF2, 0xEE, 0xE9, 0x20, 0xED, 0xEE, 0xF7, 0xFC, 0xFE,
    ]);
    bytes.addAll(utf8.encode('\n\n'));
    expect(
      parseSubtitleBytes(bytes).captions.single.text,
      'Я не могу поверить в то, что случилось здесь этой ночью',
    );
  });

  test('a declared charset beats the sniff', () {
    final bytes = <int>[];
    bytes.addAll(utf8.encode('1\n00:00:01,000 --> 00:00:02,000\n'));
    // 'ما' — two bytes, far too few for any guess, so only the declaration
    // can get this right.
    bytes.addAll(const [0xE3, 0xC7]);
    bytes.addAll(utf8.encode('\n\n'));
    final r = parseSubtitleBytes(
      bytes,
      charset: 'text/plain; charset=windows-1256',
    );
    expect(r.captions.single.text, 'ما');
  });

  test('utf-16 with a BOM is decoded instead of discarded', () {
    const srt = '1\n00:00:01,000 --> 00:00:02,000\nHello\n\n';
    for (final little in const [true, false]) {
      final bytes = <int>[little ? 0xFF : 0xFE, little ? 0xFE : 0xFF];
      for (final unit in srt.codeUnits) {
        bytes.addAll(
          little ? [unit & 0xFF, unit >> 8] : [unit >> 8, unit & 0xFF],
        );
      }
      final r = parseSubtitleBytes(bytes);
      expect(r.isSuccess, true, reason: 'littleEndian=$little');
      expect(r.captions.single.text, 'Hello');
    }
  });

  test('a utf-8 BOM does not reach the format sniff', () {
    final bytes = <int>[
      0xEF,
      0xBB,
      0xBF,
      ...utf8.encode('WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nHi\n'),
    ];
    final r = parseSubtitleBytes(bytes);
    expect(r.isSuccess, true);
    expect(r.captions.single.text, 'Hi');
  });

  test('utf8 still wins when valid', () {
    final bytes = utf8.encode('1\n00:00:01,000 --> 00:00:02,000\nПривет\n\n');
    expect(parseSubtitleBytes(bytes).captions.single.text, 'Привет');
  });

  test('ASS dialogue converts instead of throwing', () {
    const ass =
        '[Script Info]\nTitle: x\n\n[Events]\n'
        'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n'
        r'Dialogue: 0,0:00:01.00,0:00:03.50,Default,,0,0,0,,{\an8}Hello, world'
        '\n';
    final r = parseSubtitleText(ass);
    expect(r.isSuccess, true);
    expect(r.captions.single.text, 'Hello, world');
    expect(
      r.captions.single.end,
      const Duration(seconds: 3, milliseconds: 500),
    );
  });

  test('VTT body is not fed to the SRT parser', () {
    const vtt = 'WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nHi\n';
    final r = parseSubtitleText(vtt);
    expect(r.isSuccess, true);
  });

  test('html / zip / empty all fail explicitly', () {
    expect(
      parseSubtitleText('<!DOCTYPE html><html><body>no</body></html>').failure,
      SubtitleParseFailure.html,
    );
    expect(
      parseSubtitleBytes([0x50, 0x4B, 0x03, 0x04, 0x00]).failure,
      SubtitleParseFailure.archive,
    );
    expect(parseSubtitleBytes(const []).failure, SubtitleParseFailure.empty);
    expect(
      parseSubtitleText('just some prose').failure,
      SubtitleParseFailure.unsupportedFormat,
    );
  });

  test('gzip is unwrapped', () {
    final raw = utf8.encode('1\n00:00:01,000 --> 00:00:02,000\nOne\n\n');
    final gz = gzipEncodeForTest(raw);
    expect(parseSubtitleBytes(gz).captions.single.text, 'One');
  });
}

List<int> gzipEncodeForTest(List<int> bytes) => gzip.encode(bytes);
