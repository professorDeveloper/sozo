// Opened over the player the lock is sideways, and the pad was a fixed column
// of 640 points: only 1-2-3 could be reached.
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/features/app_lock/domain/entities/pin_check.dart';
import 'package:soplay/features/app_lock/domain/repositories/app_lock_repository.dart';
import 'package:soplay/features/app_lock/presentation/pages/pin_setup_page.dart';
import 'package:soplay/features/app_lock/presentation/pages/pin_verify_page.dart';
import 'package:soplay/features/app_lock/presentation/widgets/pin_dots.dart';
import 'package:soplay/features/private_list/presentation/pages/private_unlock_page.dart';

class _Lock implements AppLockRepository {
  bool readable = true;
  final tried = <String>[];

  @override
  bool get isEnabled => true;
  @override
  int get pinLength => 4;
  @override
  bool get isBiometricPreferred => false;
  @override
  Future<bool> isBiometricAvailable() async => false;
  @override
  Future<DateTime?> lockedOutUntil() async => null;
  @override
  Future<bool> isPinReadable() async => readable;
  @override
  Future<PinCheckResult> checkPin(String pin) async {
    tried.add(pin);
    return const PinCheckResult.wrong(3);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Screen = ({Size size, EdgeInsets inset});

const _screens = <String, _Screen>{
  'the smallest iPhone': (
    size: Size(320, 568),
    inset: EdgeInsets.only(top: 20),
  ),
  'a short Android': (
    size: Size(360, 640),
    inset: EdgeInsets.only(top: 24, bottom: 48),
  ),
  'iPhone SE': (size: Size(375, 667), inset: EdgeInsets.only(top: 20)),
  'iPhone SE sideways': (size: Size(667, 375), inset: EdgeInsets.zero),
  'iPhone 14 sideways': (
    size: Size(844, 390),
    inset: EdgeInsets.only(left: 47, right: 47, bottom: 21),
  ),
  'iPhone 14': (
    size: Size(390, 844),
    inset: EdgeInsets.only(top: 47, bottom: 34),
  ),
};

void _speak(String language) => Localization.load(
  Locale(language),
  translations: Translations(
    jsonDecode(File('assets/translations/$language.json').readAsStringSync())
        as Map<String, dynamic>,
  ),
);

void main() {
  late _Lock lock;

  setUp(() async {
    debugPhoneLayout = true;
    await getIt.reset();
    getIt.registerSingleton<AppLockRepository>(lock = _Lock());
  });
  tearDown(() => debugPhoneLayout = false);

  Future<void> open(
    WidgetTester tester,
    Widget page,
    _Screen screen,
    double scale,
  ) async {
    tester.view.physicalSize = screen.size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            padding: screen.inset,
            textScaler: TextScaler.linear(scale),
          ),
          child: child!,
        ),
        home: page,
      ),
    );
    await tester.pumpAndSettle();
  }

  void wholePadOnScreen(WidgetTester tester, _Screen screen) {
    final safe = screen.inset.deflateRect(Offset.zero & screen.size);
    for (final key in [
      for (var i = 0; i < 10; i++) find.text('$i'),
      find.byIcon(Icons.backspace_outlined),
    ]) {
      final button = find
          .ancestor(of: key, matching: find.byType(InkWell))
          .first;
      final rect = tester.getRect(button);
      expect(rect.shortestSide, greaterThanOrEqualTo(44), reason: '$key');
      expect(
        safe.contains(rect.topLeft) &&
            safe.contains(rect.bottomRight - const Offset(1, 1)),
        isTrue,
        reason: '$key at $rect in $safe',
      );
      expect(button.hitTestable(), findsOneWidget, reason: '$key');
    }
    final dots = tester.getRect(find.byType(PinDots));
    expect(safe.contains(dots.topLeft), isTrue, reason: 'dots $dots');
    expect(safe.contains(dots.bottomRight), isTrue, reason: 'dots $dots');
  }

  final pages = <String, Widget Function()>{
    'app lock': () => const PinVerifyPage(),
    'private list': () => const PrivateUnlockPage(),
    'changing the PIN': () => const PinSetupPage(changeMode: true),
  };

  for (final page in pages.entries) {
    for (final screen in _screens.entries) {
      for (final scale in const [1.0, 1.6]) {
        testWidgets('${page.key}: ${screen.key}, text at $scale', (
          tester,
        ) async {
          _speak('ru');
          await open(tester, page.value(), screen.value, scale);
          wholePadOnScreen(tester, screen.value);

          for (final digit in ['1', '5', '9']) {
            await tester.tap(find.text(digit));
          }
          await tester.pump();
          await tester.tap(find.byIcon(Icons.backspace_outlined));
          await tester.pump();
          await tester.tap(find.text('7'));
          await tester.pump();
          await tester.tap(find.text('0'));
          await tester.pumpAndSettle();
          expect(lock.tried, ['1570']);
          // With the wrong-PIN line under the dots as well.
          wholePadOnScreen(tester, screen.value);
        });
      }
    }
  }

  testWidgets('the way out of an unreadable PIN fits too', (tester) async {
    lock.readable = false;
    for (final screen in _screens.values) {
      for (final scale in const [1.0, 1.6]) {
        _speak('ru');
        await tester.pumpWidget(const SizedBox());
        await open(tester, const PinVerifyPage(), screen, scale);
        wholePadOnScreen(tester, screen);
        final reset = find.byType(TextButton);
        expect(reset.hitTestable(), findsOneWidget);
        expect(
          tester.getRect(reset).bottom,
          lessThanOrEqualTo(screen.size.height - screen.inset.bottom),
        );
      }
    }
  });
}
