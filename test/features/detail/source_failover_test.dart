import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/services/source_failover.dart';
import 'package:soplay/features/detail/presentation/widgets/source_failover_countdown.dart';

void main() {
  group('SourceFailover', () {
    test('a chain of failures stops, even as the title is respelled', () {
      final f = SourceFailover();
      var title = 'Naruto';
      var moves = 0;
      for (final source in ['a', 'b', 'c', 'd', 'e', 'f']) {
        if (!f.shouldMove(title, 5, source)) break;
        final next = 'Naruto ($source)';
        f.moved(title, 5, next);
        title = next;
        moves++;
      }
      expect(moves, SourceFailover.maxMoves);
      expect(f.failedFor(title, 5), {'a', 'b', 'c', 'd'});
    });

    test('no is remembered, for this episode only', () {
      final f = SourceFailover()..decline('Naruto', 5);
      expect(f.shouldMove('Naruto', 5, 'a'), isFalse);
      expect(f.shouldMove('Naruto', 6, 'a'), isTrue);
    });

    test('one that played starts afresh', () {
      final f = SourceFailover();
      f.shouldMove('X', null, 'a');
      for (var i = 0; i < 3; i++) {
        f.moved('X', null, 'X');
      }
      expect(f.shouldMove('X', null, 'b'), isFalse);
      f.played('X', null);
      expect(f.shouldMove('X', null, 'b'), isTrue);
      expect(f.failedFor('X', null), {'b'});
    });
  });

  group('countdown', () {
    testWidgets('counts to the switch once', (tester) async {
      var moved = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SourceFailoverCountdown(
              onElapsed: () => moved++,
              onCancel: () {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 4));
      expect(moved, 0);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 5));
      expect(moved, 1);
    });

    testWidgets('waits while a sheet is over the player', (tester) async {
      var moved = 0;
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) {
                context = c;
                return SourceFailoverCountdown(
                  onElapsed: () => moved++,
                  onCancel: () {},
                );
              },
            ),
          ),
        ),
      );
      showModalBottomSheet<void>(
        context: context,
        builder: (_) => const SizedBox(height: 50),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 8));
      expect(moved, 0);
    });
  });
}
