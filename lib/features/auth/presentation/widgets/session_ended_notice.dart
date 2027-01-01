import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_state.dart';

/// Says that the session has ended, on whatever page that happens: until now
/// the account was simply gone.
class SessionEndedNotice extends StatelessWidget {
  const SessionEndedNotice({
    super.key,
    required this.child,
    required this.onSignIn,
  });

  final Widget child;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) => BlocListener<AuthBloc, AuthState>(
    listenWhen: (_, next) => next is AuthSessionEnded,
    listener: (context, _) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('auth.session_ended'.tr()),
          duration: const Duration(seconds: 12),
          persist: false,
          action: SnackBarAction(
            label: 'auth.sign_in'.tr(),
            onPressed: onSignIn,
          ),
        ),
      ),
    child: child,
  );
}
