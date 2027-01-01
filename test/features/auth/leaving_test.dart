// Leaving the account: what the bloc does first, and what it tells the viewer.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/auth/data/models/user_model.dart';
import 'package:soplay/features/auth/data/services/google_auth_service.dart';
import 'package:soplay/features/auth/domain/entities/user_entity.dart';
import 'package:soplay/features/auth/domain/repositories/auth_repository.dart';
import 'package:soplay/features/auth/domain/usecases/forgot_password_usecase.dart';
import 'package:soplay/features/auth/domain/usecases/google_login_usecase.dart';
import 'package:soplay/features/auth/domain/usecases/login_usecase.dart';
import 'package:soplay/features/auth/domain/usecases/register_usecase.dart';
import 'package:soplay/features/auth/domain/usecases/resend_otp_usecase.dart';
import 'package:soplay/features/auth/domain/usecases/verify_otp_usecase.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_event.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_state.dart';
import 'package:soplay/features/auth/presentation/widgets/session_ended_notice.dart';
import 'package:soplay/features/my_list/domain/usecases/sync_favorites_usecase.dart';
import 'package:soplay/features/notifications/data/services/notification_service.dart';

final _steps = <String>[];

class _Repository implements AuthRepository {
  _Repository(this.hive);
  final HiveService hive;

  @override
  Future<void> logout() async {
    await hive.clearAuth();
    _steps.add('wiped');
  }

  @override
  Future<void> clearLocalSession() => logout();

  @override
  Future<Result<UserEntity>> getProfile() async => Success(hive.getUser()!);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Google implements GoogleAuthService {
  @override
  Future<void> signOut() async => _steps.add('google');
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// A phone without Google's services.
class _Push implements NotificationService {
  @override
  Future<void> setup() async {}
  @override
  Future<void> unregister() async {
    _steps.add('push');
    throw StateError('SERVICE_NOT_AVAILABLE');
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Sync implements SyncFavoritesUseCase {
  @override
  Future<void> call() async {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late HiveService hive;

  setUp(() async {
    _steps.clear();
    for (final box in [AppConstants.authBox, AppConstants.settingsBox]) {
      await Hive.openBox(box, bytes: Uint8List(0));
    }
    hive = HiveService();
  });

  tearDown(Hive.close);

  Future<AuthBloc> start({bool signedIn = true}) async {
    if (signedIn) {
      await hive.saveAuth(
        accessToken: 'a',
        refreshToken: 'r',
        user: UserModel.fromJson(const {'_id': 'u1', 'username': 'somebody'}),
      );
    }
    final repository = _Repository(hive);
    return AuthBloc(
      loginUseCase: LoginUseCase(repository),
      googleLoginUseCase: GoogleLoginUseCase(repository),
      googleAuthService: _Google(),
      registerUseCase: RegisterUseCase(repository),
      verifyOtpUseCase: VerifyOtpUseCase(repository),
      resendOtpUseCase: ResendOtpUseCase(repository),
      requestPasswordResetUseCase: RequestPasswordResetUseCase(repository),
      resetPasswordUseCase: ResetPasswordUseCase(repository),
      authRepository: repository,
      hiveService: hive,
      notificationService: _Push(),
      syncFavorites: _Sync(),
    );
  }

  test('signing out works on a phone without Google services', () async {
    final bloc = await start();
    addTearDown(bloc.close);
    await pumpEventQueue();
    expect(bloc.state, isA<AuthLoaded>());

    bloc.add(const AuthLogoutRequested());
    await pumpEventQueue();
    expect(bloc.state, AuthInitial());
    expect(hive.getToken(), isNull);
    expect(_steps, ['wiped', 'google', 'push']);
  });

  test('a session the server ended is wiped and said', () async {
    final bloc = await start();
    addTearDown(bloc.close);
    await pumpEventQueue();
    bloc.add(const AuthSessionExpired());
    await pumpEventQueue();
    expect(bloc.state, isA<AuthSessionEnded>());
    expect(bloc.state, isA<AuthInitial>());
    expect(_steps.first, 'wiped');
  });

  test('one that ended before the app was up is wiped as well', () async {
    final bloc = await start(signedIn: false);
    addTearDown(bloc.close);
    bloc.add(const AuthSessionExpired());
    await pumpEventQueue();
    expect(_steps, contains('wiped'));
  });

  test(
    'the push of a ban, tapped by a guest, takes nothing from him',
    () async {
      final bloc = await start(signedIn: false);
      addTearDown(bloc.close);
      bloc.add(const AuthSessionExpired(banned: true));
      await pumpEventQueue();
      expect(_steps, isEmpty);
    },
  );

  testWidgets('the viewer is told, and can sign in from there', (tester) async {
    late AuthBloc bloc;
    await tester.runAsync(() async {
      bloc = await start();
      await pumpEventQueue();
    });
    var opened = 0;
    await tester.pumpWidget(
      BlocProvider.value(
        value: bloc,
        child: MaterialApp(
          builder: (_, child) =>
              SessionEndedNotice(onSignIn: () => opened++, child: child!),
          home: const Scaffold(body: Text('page')),
        ),
      ),
    );
    await tester.runAsync(() async {
      bloc.add(const AuthSessionExpired());
      await pumpEventQueue();
    });
    await tester.pumpAndSettle();
    expect(find.text('auth.session_ended'), findsOneWidget);
    await tester.tap(find.text('auth.sign_in'));
    expect(opened, 1);
    await tester.pumpAndSettle();
    expect(find.text('auth.session_ended'), findsNothing);
    await tester.runAsync(bloc.close);
  });
}
