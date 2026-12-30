import 'dart:async';

import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_state.dart';
import 'package:soplay/features/auth/presentation/pages/otp_verify_page.dart';

class _Bloc implements AuthBloc {
  _Bloc(this.state);
  @override
  final AuthState state;
  @override
  Stream<AuthState> get stream => const Stream.empty();
  @override
  bool get isClosed => false;
  @override
  Future<void> close() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  Future<void> show(
    WidgetTester tester, {
    required Duration cooldown,
    double scale = 1,
    TextDirection direction = TextDirection.ltr,
  }) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(320, 700),
            textScaler: TextScaler.linear(scale),
          ),
          child: Directionality(
            textDirection: direction,
            child: BlocProvider<AuthBloc>.value(
              value: _Bloc(
                AuthOtpPending(
                  email: 'someone@example.com',
                  cooldownUntil: DateTime.now().add(cooldown),
                ),
              ),
              child: const OtpVerifyPage(email: 'someone@example.com'),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('every word on it is a translation', (tester) async {
    await show(tester, cooldown: const Duration(seconds: -1));
    expect(find.textContaining('auth.code_sent_to'), findsOneWidget);
    expect(find.text('auth.code_not_received'), findsOneWidget);
    expect(find.text('auth.resend_code'), findsOneWidget);
    expect(
      tester
          .getSize(find.widgetWithText(TextButton, 'auth.resend_code'))
          .height,
      greaterThanOrEqualTo(44),
    );
  });

  for (final direction in TextDirection.values) {
    testWidgets('large text wraps instead of overflowing, $direction', (
      tester,
    ) async {
      await show(
        tester,
        cooldown: const Duration(seconds: 40),
        scale: 2,
        direction: direction,
      );
      expect(find.text('auth.resend_in'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
