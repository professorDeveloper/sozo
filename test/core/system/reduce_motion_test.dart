import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/system/reduce_motion.dart';

void main() {
  testWidgets('Reduce Motion on an iPhone reaches the whole app, live', (
    tester,
  ) async {
    late bool still;
    await tester.pumpWidget(
      ReduceMotionScope(
        child: Builder(
          builder: (context) {
            still = MediaQuery.disableAnimationsOf(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(still, isFalse);

    // Its own flag: disableAnimations stays off.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(reduceMotion: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    expect(still, isTrue);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    await tester.pump();
    expect(still, isFalse);
  });
}
