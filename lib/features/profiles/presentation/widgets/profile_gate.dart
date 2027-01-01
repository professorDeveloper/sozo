import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/router/app_router.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_state.dart';
import 'package:soplay/features/profiles/data/profile_session.dart';

/// Shows the profile picker when it is due but nobody navigated to it: after
/// a sign-in to an account with several profiles, or when the active profile
/// was deleted on another device.
///
/// After a sign-in it waits for Home to be on top: the sign-in closes onto the
/// page it was opened from, and the picker would take that page away. A
/// deleted profile is not waited for, and pages over Home go.
class ProfileGate extends StatefulWidget {
  const ProfileGate({super.key, required this.child});

  final Widget child;

  @override
  State<ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends State<ProfileGate> {
  final ProfileSession _session = getIt<ProfileSession>();
  bool _pending = false;
  bool _signedIn = false;

  @override
  void initState() {
    super.initState();
    _session.pickRequests.addListener(_request);
    AppRouter.router.routerDelegate.addListener(_tryShow);
  }

  @override
  void dispose() {
    _session.pickRequests.removeListener(_request);
    AppRouter.router.routerDelegate.removeListener(_tryShow);
    super.dispose();
  }

  void _request() => _ask(signedIn: false);

  void _ask({required bool signedIn}) {
    _pending = true;
    _signedIn = signedIn;
    _tryShow();
  }

  void _tryShow() {
    if (!_pending) return;
    if (!_session.shouldPick) {
      _pending = false;
      return;
    }
    final pages = AppRouter.router.routerDelegate.currentConfiguration;
    final path = _signedIn && pages.isNotEmpty
        ? pages.last.matchedLocation
        : pages.uri.path;
    if (path == '/profiles') {
      _pending = false;
    } else if (path == '/main') {
      _pending = false;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => AppRouter.router.go('/profiles'),
      );
    }
  }

  Future<void> _onSignedIn() async {
    await _session.refresh();
    if (mounted && _session.shouldPick) _ask(signedIn: true);
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<AuthBloc, AuthState>(
      listenWhen: (prev, next) => prev is! AuthLoaded && next is AuthLoaded,
      listener: (_, _) => _onSignedIn(),
      child: widget.child,
    );
  }
}
