// A sign-in closes over the page it was opened from.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/auth/data/models/user_model.dart';
import 'package:soplay/features/onboarding/presentation/controllers/onboarding_controller.dart';
import 'package:soplay/features/onboarding/presentation/onboarding_navigation.dart';
import 'package:soplay/features/watch_party/domain/pending_party_code.dart';

class _Setup implements OnboardingController {
  @override
  bool get active => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Invite implements PendingPartyCode {
  String? code;
  @override
  Future<String?> take() async {
    final c = code;
    code = null;
    return c;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late GoRouter router;
  late _Invite invite;

  setUp(() async {
    await getIt.reset();
    for (final box in [AppConstants.authBox, AppConstants.settingsBox]) {
      await Hive.openBox(box, bytes: Uint8List(0));
    }
    final hive = HiveService();
    await hive.saveAuth(
      accessToken: 'a',
      refreshToken: 'r',
      user: UserModel(id: 'u', email: ''),
    );
    invite = _Invite();
    getIt
      ..registerSingleton<HiveService>(hive)
      ..registerSingleton<OnboardingController>(_Setup())
      ..registerSingleton<PendingPartyCode>(invite);
    router = GoRouter(
      initialLocation: '/main',
      routes: [
        for (final path in [
          '/main',
          '/detail',
          '/login',
          '/register',
          '/otp',
          '/onboarding',
          '/watch-party',
        ])
          GoRoute(
            path: path,
            builder: (_, state) => PopScope(
              canPop: path != '/otp',
              child: Scaffold(body: Text('${state.uri}')),
            ),
          ),
      ],
    );
  });

  tearDown(() async {
    await getIt.reset();
    await Hive.close();
  });

  List<String> stack() => [
    for (final m in router.routerDelegate.currentConfiguration.matches)
      m.matchedLocation,
  ];

  Future<void> signIn(WidgetTester tester, String from) async {
    final context = tester.element(find.text(from));
    // The page under the code hears of the same sign-in.
    await tester.runAsync(() async {
      await goAfterAuth(context);
      await goAfterAuth(context);
    });
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, List<String> pages) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    for (final page in pages) {
      router.push(page);
      await tester.pumpAndSettle();
    }
  }

  testWidgets('from a title, back to the title', (tester) async {
    await open(tester, ['/detail']);
    Object? answer = 'none';
    router.push('/login').then((a) => answer = a);
    await tester.pumpAndSettle();
    await signIn(tester, '/login');
    expect(stack(), ['/main', '/detail']);
    expect(find.text('/detail'), findsOneWidget);
    expect(answer, isNull, reason: 'what waited for the sign-in goes on');
  });

  testWidgets('also by way of a new account and its code', (tester) async {
    await open(tester, ['/detail', '/register', '/otp']);
    await signIn(tester, '/otp');
    expect(stack(), ['/main', '/detail']);
  });

  testWidgets('with nothing under it, Home', (tester) async {
    await open(tester, []);
    router.go('/login');
    await tester.pumpAndSettle();
    await signIn(tester, '/login');
    expect(stack(), ['/main']);
  });

  testWidgets('over the setup, Home', (tester) async {
    router.go('/onboarding');
    await open(tester, ['/login']);
    await signIn(tester, '/login');
    expect(stack(), ['/main']);
  });

  testWidgets('a party invite is opened once, over Home', (tester) async {
    await open(tester, ['/watch-party', '/login']);
    invite.code = 'ABC';
    await signIn(tester, '/login');
    expect(stack(), ['/main', '/watch-party']);
    expect(find.text('/watch-party?code=ABC'), findsOneWidget);
  });
}
