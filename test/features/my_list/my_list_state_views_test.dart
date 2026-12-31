import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/my_list/presentation/widgets/my_list_state_views.dart';

import '../../support/desktop_app.dart';

void main() {
  setUpAll(prepareTranslations);

  for (final (size, width) in const [
    (Size(1920, 1080), 560.0),
    (Size(390, 844), 342.0),
  ]) {
    testWidgets('the empty list is $width wide at ${size.width}', (
      tester,
    ) async {
      setWindow(tester, size);
      await tester.pumpWidget(
        desktopApp(
          home: Scaffold(body: MyListEmptyView(onBrowse: () {})),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final button = tester.getSize(find.byType(ElevatedButton)).width;
      expect(button, lessThan(width));
      expect(button, greaterThan(width - 80));
    });
  }
}
