import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_state.dart';

/// Tells a page that somebody signed in over it: it is still there when the
/// sign-in closes, with what it drew for a guest.
class OnSignedIn extends StatefulWidget {
  const OnSignedIn({super.key, required this.then, required this.child});

  final VoidCallback then;
  final Widget child;

  @override
  State<OnSignedIn> createState() => _OnSignedInState();
}

class _OnSignedInState extends State<OnSignedIn> {
  StreamSubscription<AuthState>? _sub;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthBloc?>();
    if (auth == null) return;
    var signedIn = auth.state is AuthLoaded;
    _sub = auth.stream.listen((state) {
      final was = signedIn;
      signedIn = state is AuthLoaded;
      if (signedIn && !was) widget.then();
    });
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
