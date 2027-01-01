import 'package:equatable/equatable.dart';

abstract class AuthEvent extends Equatable {
  const AuthEvent();

  @override
  List<Object?> get props => [];
}

class AuthStarted extends AuthEvent {
  const AuthStarted();
}

class AuthLoginRequested extends AuthEvent {
  final String identifier;
  final String password;

  const AuthLoginRequested({required this.identifier, required this.password});

  @override
  List<Object?> get props => [identifier, password];
}

class AuthGoogleRequested extends AuthEvent {
  const AuthGoogleRequested();
}

class AuthRegisterRequested extends AuthEvent {
  final String username;
  final String email;
  final String password;

  const AuthRegisterRequested({
    required this.email,
    required this.password,
    required this.username,
  });

  @override
  List<Object?> get props => [email, password, username];
}

class AuthOtpVerifyRequested extends AuthEvent {
  final String email;
  final String code;

  const AuthOtpVerifyRequested({required this.email, required this.code});

  @override
  List<Object?> get props => [email, code];
}

class AuthOtpResendRequested extends AuthEvent {
  final String email;

  const AuthOtpResendRequested(this.email);

  @override
  List<Object?> get props => [email];
}

class AuthOtpReset extends AuthEvent {
  const AuthOtpReset();
}

/// Ask for a reset code. Also the resend, since the server treats a second
/// forgot-password call as one — there is no separate resend endpoint for this
/// flow and inventing a client-side one would just drift.
class AuthPasswordResetRequested extends AuthEvent {
  final String email;
  final bool isResend;

  const AuthPasswordResetRequested({
    required this.email,
    this.isResend = false,
  });

  @override
  List<Object?> get props => [email, isResend];
}

class AuthPasswordResetSubmitted extends AuthEvent {
  final String email;
  final String code;
  final String newPassword;

  const AuthPasswordResetSubmitted({
    required this.email,
    required this.code,
    required this.newPassword,
  });

  @override
  List<Object?> get props => [email, code, newPassword];
}

class AuthLogoutRequested extends AuthEvent {
  const AuthLogoutRequested();
}

/// The account is gone from the server; what is left is this device.
class AuthAccountDeleted extends AuthEvent {
  const AuthAccountDeleted();
}

/// The server ended the session. [banned] when it is a ban that did: signing
/// in again would not help, and the push says so itself.
class AuthSessionExpired extends AuthEvent {
  const AuthSessionExpired({this.banned = false});

  final bool banned;

  @override
  List<Object?> get props => [banned];
}

class AuthProfileRefreshRequested extends AuthEvent {
  const AuthProfileRefreshRequested();
}
