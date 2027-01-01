// The App Store build has emoji reactions only: words from strangers over a
// film had nobody to report and no way to block them.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/comments/data/datasources/timed_reactions_data_source.dart';
import 'package:soplay/features/comments/domain/timed_reactions.dart';
import 'package:soplay/features/comments/presentation/widgets/reaction_picker.dart';

class _Server implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode({
      'buckets': [
        {
          't': 5,
          'total': 7,
          'items': [
            {'kind': 'emoji', 'value': '🔥', 'count': 4},
            {'kind': 'text', 'value': 'rude words', 'count': 3},
          ],
        },
        {
          't': 9,
          'total': 1,
          'items': [
            {'kind': 'text', 'value': 'more', 'count': 1},
          ],
        },
      ],
    }),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  Future<ReactionTimeline> fetch({required bool emojiOnly}) =>
      TimedReactionsDataSource(
        dio: Dio()..httpClientAdapter = _Server(),
        emojiOnly: emojiOnly,
      ).fetch(provider: 'p', contentUrl: 'u', episodeKey: 'e');

  test('what others typed is left out', () async {
    final store = await fetch(emojiOnly: true);
    expect(store.buckets, hasLength(1));
    expect(store.buckets.single.total, 4);
    expect(store.buckets.single.items.single.value, '🔥');
  });

  test('the full build shows it as before', () async {
    final full = await fetch(emojiOnly: false);
    expect(full.buckets, hasLength(2));
    expect(full.buckets.first.total, 7);
    expect(full.buckets.first.items.last.value, 'rude words');
  });

  for (final withText in [true, false]) {
    testWidgets('the picker ${withText ? 'offers' : 'has no'} text', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showReactionPicker(context, withText: withText),
              child: const Text('react'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('react'));
      await tester.pumpAndSettle();
      expect(find.text('🔥'), findsOneWidget);
      expect(
        find.byTooltip('player.reaction_text'),
        withText ? findsOneWidget : findsNothing,
      );
    });
  }
}
