import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/presentation/widgets/tracking_sheet.dart';

class _Editor implements TrackerEditor {
  bool fails = false;
  int removed = 0;
  final saved = <int?>[];

  @override
  String get name => 'Tracker';
  @override
  Widget get logo => const SizedBox.square(dimension: 28);
  @override
  Color get accent => Colors.blue;
  @override
  String get saveFailed => 'could not save';
  @override
  String removeConfirm(String title) => 'remove $title and its progress?';
  @override
  bool get isManga => false;
  @override
  List<TrackerStatus> get statuses => const [
    TrackerStatus('CURRENT', 'Watching'),
    TrackerStatus('PAUSED', 'Paused'),
  ];
  @override
  Future<TrackerEntry?> load() async => null;
  @override
  Future<TrackerEntry> save(
    TrackerEntry current, {
    String? status,
    int? progress,
    int? score,
  }) async {
    if (fails) throw Exception('no route to host');
    saved.add(progress);
    return current.copyWith(status: status, progress: progress, score: score);
  }

  @override
  Future<void> remove(TrackerEntry current) async {
    if (fails) throw Exception('no route to host');
    removed++;
  }
}

void main() {
  late _Editor editor;

  Future<void> open(WidgetTester tester) async {
    editor = _Editor();
    tester.view
      ..physicalSize = const Size(400, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => TrackingSheet.show(
                context,
                editor: editor,
                title: 'Fixture',
                entry: const TrackerEntry(
                  status: 'CURRENT',
                  progress: 5,
                  total: 12,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  final sheet = find.byType(TrackingSheet);
  final remove = find.text('detail.tracking_remove');

  testWidgets('taking a title off the list is asked first', (tester) async {
    await open(tester);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.text('remove Fixture and its progress?'), findsOneWidget);
    expect(editor.removed, 0);

    await tester.tap(find.text('general.cancel'));
    await tester.pumpAndSettle();
    expect(editor.removed, 0);
    expect(sheet, findsOneWidget);

    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.text('general.remove'));
    await tester.pumpAndSettle();
    expect(editor.removed, 1);
    expect(sheet, findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('what went wrong is said in the sheet, until the next try', (
    tester,
  ) async {
    await open(tester);
    editor.fails = true;
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    final error = find.descendant(
      of: sheet,
      matching: find.text('could not save'),
    );
    expect(error, findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('5 / 12'), findsOneWidget);

    editor.fails = false;
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    expect(find.text('6 / 12'), findsOneWidget);
  });

  testWidgets('a removal that fails keeps the sheet and says so', (
    tester,
  ) async {
    await open(tester);
    editor.fails = true;
    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.text('general.remove'));
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
    expect(find.text('could not save'), findsOneWidget);
  });

  testWidgets('the steps are named, and so are their long presses', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    final more = tester.getSemantics(
      find.bySemanticsLabel('detail.tracking_more'),
    );
    expect(more.getSemanticsData().flagsCollection.isButton, isTrue);
    final less = tester.getSemantics(
      find.bySemanticsLabel('detail.tracking_less'),
    );
    final action = CustomSemanticsAction.getIdentifier(
      const CustomSemanticsAction(label: 'detail.tracking_to_zero'),
    );
    expect(less.getSemanticsData().customSemanticsActionIds, contains(action));
    semantics.dispose();
  });
}
