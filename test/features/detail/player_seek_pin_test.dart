// What holds the seek bar's thumb while a seek is in flight, and what the
// pointer-rate overlays are allowed to rebuild.
//
// The bar used to be pinned by `_clearDragAfterSeek`: a wall-clock latch that
// released after exactly one second whether or not the seek had landed. When
// it fired before an HLS seek resolved, the thumb dropped back to the stale
// position the engine was still reporting — the backwards snap — and the real
// landing arriving later was the forward jump. It also had no owner, so a
// second grab inside that second let the previous seek's listener wipe the
// live drag, and it was armed even when `_seekTo` had refused to issue the
// seek at all.
//
// PlayerPage needs the service locator, Hive and a video engine, so it is not
// pumped here; these scan the source in the same style as
// player_controls_visibility_test.dart and player_dock_source_test.dart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const dir = 'lib/features/detail/presentation/pages';
  String read(String name) => File('$dir/$name').readAsStringSync();

  Map<String, String> playerParts() => {
    for (final f in Directory(
      dir,
    ).listSync().whereType<File>().where((f) => f.path.contains('player_page')))
      f.uri.pathSegments.last: f.readAsStringSync(),
  };

  /// Character ranges covered by a call to [open], parentheses balanced.
  List<(int, int)> callRanges(String source, String open) {
    final ranges = <(int, int)>[];
    for (final m in RegExp(RegExp.escape(open)).allMatches(source)) {
      var depth = 0;
      for (var i = m.end - 1; i < source.length; i++) {
        final ch = source[i];
        if (ch == '(') depth++;
        if (ch == ')') {
          depth--;
          if (depth == 0) {
            ranges.add((m.start, i));
            break;
          }
        }
      }
    }
    return ranges;
  }

  /// The declaration starting at [signature], signature and body together.
  ///
  /// Paren depth is tracked alongside brace depth so that the `{` of a named
  /// parameter list is not mistaken for the start of the body.
  String body(String source, String signature) {
    final start = source.indexOf(signature);
    expect(start, isNonNegative, reason: signature);
    var parens = 0;
    var braces = 0;
    for (var i = start; i < source.length; i++) {
      switch (source[i]) {
        case '(':
          parens++;
        case ')':
          parens--;
        case '{':
          if (parens == 0) braces++;
        case '}':
          if (parens != 0) continue;
          braces--;
          if (braces == 0) return source.substring(start, i + 1);
      }
    }
    fail('unterminated $signature');
  }

  test('the wall-clock drag pin is gone from every part of the page', () {
    for (final MapEntry(key: name, value: source) in playerParts().entries) {
      expect(source, isNot(contains('_clearDragAfterSeek')), reason: name);
    }
  });

  test('nothing releases the thumb on a timer any more', () {
    // The release has to be the engine saying the seek landed, never a clock.
    // Any write of _sliderDragValue from inside a delayed callback is that
    // bug coming back under another name.
    final offenders = <String>[];
    for (final MapEntry(key: name, value: source) in playerParts().entries) {
      final delayed = [
        ...callRanges(source, 'Future.delayed('),
        ...callRanges(source, 'Timer('),
      ];
      for (final m in RegExp(
        r'_sliderDragValue\.value\s*=',
      ).allMatches(source)) {
        if (delayed.any((r) => m.start > r.$1 && m.start < r.$2)) {
          final line = '\n'.allMatches(source.substring(0, m.start)).length + 1;
          offenders.add('$name:$line');
        }
      }
    }
    expect(offenders, isEmpty);
  });

  test(
    'the bar reads the drag, then the engine\'s intent, then the playhead',
    () {
      final controls = read('player_page.controls.dart');
      // Three sources in this order. The middle one is the fix: without it the
      // bar fell through to a position AVPlayer was still polling from before
      // the seek.
      expect(
        controls,
        contains(
          RegExp(
            r'final pending = c\.pendingSeekTarget;\s*'
            r'final sliderVal =\s*'
            r'dragVal \?\?\s*'
            r'pending\?\.inMilliseconds\.toDouble\(\) \?\?',
          ),
        ),
      );
      // The elapsed label has to follow the thumb, or the two disagree for as
      // long as the seek is outstanding.
      expect(
        controls,
        contains(
          RegExp(
            r'final displayPos = dragVal != null\s*'
            r'\? Duration\(milliseconds: dragVal\.toInt\(\)\)\s*'
            r': pending \?\? value\.position;',
          ),
        ),
      );
    },
  );

  test('releasing the bar hands the drag value straight back', () {
    final onChangeEnd = body(
      read('player_page.controls.dart'),
      'onChangeEnd: (v)',
    );
    expect(onChangeEnd, contains('_issueSeek('));
    expect(onChangeEnd, contains('_sliderDragValue.value = null;'));
    // No second source of truth: the drag value is released unconditionally,
    // so a refused seek leaves nothing pinned rather than pinning to a
    // position nobody is seeking to.
    expect(onChangeEnd, isNot(contains('if (')));
  });

  test('the D-pad commit releases its preview the same way', () {
    final commit = body(read('player_page.tv.dart'), 'void _tvCommitSeek()');
    expect(commit, contains('_issueSeek('));
    expect(commit, contains('_sliderDragValue.value = null;'));
  });

  test('a D-pad step carries on from the seek the last one committed', () {
    // _sliderDragValue is null once a commit has released it, so without the
    // pending target the next step would base itself on a playhead that is
    // still on its way and throw the accumulated travel away.
    expect(
      body(read('player_page.tv.dart'), 'void _tvStepSeek(int direction)'),
      contains(
        '(c.pendingSeekTarget ?? c.value.position).inMilliseconds.toDouble()',
      ),
    );
  });

  test('a relative seek steps from where the playhead is going', () {
    final controls = read('player_page.controls.dart');
    expect(
      body(controls, 'Duration get _seekBase'),
      contains('c.pendingSeekTarget ?? c.value.position'),
    );
    expect(
      controls,
      contains('_issueSeek(_seekBase + delta, source: _SeekSource.relative)'),
    );
  });

  test('every gate lives in _issueSeek, which says whether it issued', () {
    final issue = body(
      read('player_page.controls.dart'),
      'bool _issueSeek(Duration target, {required _SeekSource source})',
    );
    // The party gate first, and refusing it must not reach the engine.
    expect(issue.indexOf('_partyBlockLocal()'), isNonNegative);
    expect(
      issue.indexOf('_partyBlockLocal()'),
      lessThan(issue.indexOf('c.seekTo(')),
    );
    expect(
      issue,
      contains('if (c == null || !c.value.isInitialized) return false;'),
    );
    expect(issue, contains('_SeekSource.relative'));
    expect(issue, contains('_stallWatch.noteSeek(_now)'));
    expect(issue, contains('_partyEmit('));
    expect(issue, contains('_scheduleHide()'));
    // Clamped before it is broadcast, so peers are never sent a position past
    // the end of the file and the next relative step does not start from one.
    expect(
      issue.indexOf('_clampToMedia('),
      lessThan(issue.indexOf('_partyEmit(')),
    );
  });

  test('the swipe scrub goes through the same gate as the bar', () {
    expect(
      body(read('player_page.gestures.dart'), 'void _onHDragEnd('),
      contains('_issueSeek(state.previewPosition()'),
    );
  });

  test('a pinch and a double tap no longer rebuild the player Stack', () {
    final gestures = read('player_page.gestures.dart');
    // Both used to call setState, which rebuilds the ~20-layer Stack in
    // _PlayerPageState.build: the controls overlay, the subtitles, the
    // reaction lane, the skip button, the up-next prompt and the info
    // overlay, none of which read either field.
    for (final name in ['void _showSeekRipple(', 'void _resetZoom()']) {
      expect(body(gestures, name), isNot(contains('setState')), reason: name);
    }
    final scaleUpdate = body(gestures, 'void _onScaleUpdate(');
    expect(scaleUpdate, contains('_videoZoom.value = next;'));
    expect(scaleUpdate, isNot(contains('setState')));
  });

  test('the three pointer-rate overlays each get their own layer', () {
    final controls = read('player_page.controls.dart');
    for (final builder in [
      'Widget _buildScrubOverlay()',
      'Widget _buildSeekRipple()',
      'Widget _buildSwipeIndicator()',
    ]) {
      expect(
        body(controls, builder),
        contains('RepaintBoundary'),
        reason: builder,
      );
    }
  });

  test('both scrub cards ask about a bucket, not a millisecond', () {
    final controls = read('player_page.controls.dart');
    // _previewImage walks the VTT cue list and _segmentAt loops every skip
    // interval; both ran on every pointer sample before this.
    expect(
      body(controls, 'Widget _buildScrubOverlay()'),
      contains('final frameAt = _previewBucket(preview);'),
    );
    final card = body(controls, 'Widget _buildScrubPreviewCard(');
    expect(card, contains('final frameAt = _previewBucket(position);'));
    expect(card, contains('_previewImage(frameAt'));
    expect(card, contains('_segmentAt(frameAt)'));
    // The time still reads exactly where the thumb is.
    expect(card, contains('_formatDuration(position)'));
  });

  test('the seek row stops rebuilding once the overlay has faded out', () {
    final bottom = body(
      read('player_page.controls.dart'),
      'Widget _buildBottomBar(',
    );
    expect(
      bottom,
      contains(
        RegExp(
          r'if \(!_controlsVisible &&\s*_controlsAnimation\.isDismissed\) \{\s*'
          r'final resting = _restingSeekRow;\s*'
          r'if \(resting != null\) return resting;',
        ),
      ),
    );
    // Handing back the previous build's widget is what keeps the row's height
    // identical across the transition: an identical widget instance
    // short-circuits Element.updateChild without descending into it.
    expect(bottom, contains('return _restingSeekRow = Row('));
    expect(bottom, contains('return _restingSeekRow = _buildLiveBar();'));
  });
}
