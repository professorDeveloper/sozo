import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/auth/domain/repositories/auth_repository.dart';
import 'package:soplay/features/profile/presentation/widgets/delete_account_dialog.dart';

class _Auth implements AuthRepository {
  _Auth({this.password, this.offline = false});
  final String? password;
  bool offline;
  final asked = <String?>[];

  @override
  Future<Result<void>> deleteAccount({String? password}) async {
    asked.add(password);
    if (offline) return Failure(Exception('offline'));
    if (this.password == null || password == this.password) {
      return const Success<void>(null);
    }
    return Failure(PasswordNeeded(wrong: password != null));
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  tearDown(getIt.reset);

  Future<List<bool?>> open(WidgetTester tester, _Auth auth) async {
    getIt.registerSingleton<AuthRepository>(auth);
    final results = <bool?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => results.add(
              await showDialog<bool>(
                context: context,
                builder: (_) => const DeleteAccountDialog(),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return results;
  }

  Future<void> delete(WidgetTester tester) async {
    await tester.tap(find.text('general.delete'));
    await tester.pumpAndSettle();
  }

  testWidgets('cancelling asks the server nothing', (tester) async {
    final auth = _Auth();
    final results = await open(tester, auth);
    await tester.tap(find.text('general.cancel'));
    await tester.pumpAndSettle();
    expect(auth.asked, isEmpty);
    expect(results, [false]);
  });

  testWidgets('an account without a password goes at once', (tester) async {
    final auth = _Auth();
    final results = await open(tester, auth);
    await delete(tester);
    expect(auth.asked, [null]);
    expect(results, [true]);
  });

  testWidgets('one with a password is asked for it, and again when wrong', (
    tester,
  ) async {
    final auth = _Auth(password: 'right');
    final results = await open(tester, auth);
    expect(find.byType(TextField), findsNothing);
    await delete(tester);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('profile.delete_account_wrong'), findsNothing);

    await tester.enterText(find.byType(TextField), 'nope');
    await delete(tester);
    expect(find.text('profile.delete_account_wrong'), findsOneWidget);
    expect(results, isEmpty);

    await tester.enterText(find.byType(TextField), 'right');
    await delete(tester);
    expect(auth.asked, [null, 'nope', 'right']);
    expect(results, [true]);
  });

  testWidgets('a failure keeps the account and says so', (tester) async {
    final results = await open(tester, _Auth(offline: true));
    await delete(tester);
    expect(find.text('profile.delete_account_failed'), findsOneWidget);
    expect(results, isEmpty);
  });
}
