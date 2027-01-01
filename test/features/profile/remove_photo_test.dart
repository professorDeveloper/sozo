import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/auth/domain/entities/user_entity.dart';
import 'package:soplay/features/auth/domain/repositories/auth_repository.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_event.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_state.dart';
import 'package:soplay/features/profile/presentation/pages/profile_edit_page.dart';

class _Repository implements AuthRepository {
  String? savedPhoto;

  @override
  Future<Result<UserEntity>> updateProfile({
    String? username,
    String? displayName,
    String? photoUrl,
  }) async {
    savedPhoto = photoUrl;
    return Success(UserEntity(id: 'u', email: ''));
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Auth extends Bloc<AuthEvent, AuthState> implements AuthBloc {
  _Auth() : super(AuthInitial()) {
    on<AuthEvent>((_, _) {});
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late _Repository repository;

  setUp(() async {
    await getIt.reset();
    getIt.registerSingleton<AuthRepository>(repository = _Repository());
  });
  tearDown(getIt.reset);

  Future<void> open(WidgetTester tester) async {
    final router = GoRouter(
      initialLocation: '/edit',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const SizedBox(),
          routes: [
            GoRoute(
              path: 'edit',
              builder: (_, _) => ProfileEditPage(
                user: UserEntity(
                  id: 'u',
                  email: 'a@b.test',
                  username: 'somebody',
                  photoURL: 'https://img.test/me.jpg',
                ),
              ),
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      BlocProvider<AuthBloc>(
        create: (_) => _Auth(),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    await tester.tap(find.byType(Image));
    await tester.pumpAndSettle();
  }

  testWidgets('a removed photo goes, and Save tells the account', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('profile.remove_photo'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    expect(find.text('S'), findsOneWidget);

    await tester.tap(find.text('general.save'));
    await tester.pumpAndSettle();
    expect(repository.savedPhoto, '');
  });

  testWidgets('closing the menu keeps it', (tester) async {
    await open(tester);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('profile.remove_photo'), findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });
}
