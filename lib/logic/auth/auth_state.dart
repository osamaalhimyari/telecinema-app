import 'package:equatable/equatable.dart';

import '/features/auth/domain/entities/app_user.dart';

enum AuthStatus { unknown, signedOut, signedIn }

class AuthState extends Equatable {
  const AuthState({
    this.status = AuthStatus.unknown,
    this.user,
    this.busy = false,
    this.errorKey,
  });

  final AuthStatus status;
  final AppUser? user;

  /// An interactive sign-in is in progress (button shows a spinner).
  final bool busy;

  /// Why the last sign-in failed or why the user was signed out
  /// (`account_blocked`, `session_expired`, …) — shown on the login page.
  final String? errorKey;

  bool get isSignedIn => status == AuthStatus.signedIn;

  AuthState copyWith({
    AuthStatus? status,
    AppUser? user,
    bool clearUser = false,
    bool? busy,
    String? errorKey,
    bool clearError = false,
  }) {
    return AuthState(
      status: status ?? this.status,
      user: clearUser ? null : (user ?? this.user),
      busy: busy ?? this.busy,
      errorKey: clearError ? null : (errorKey ?? this.errorKey),
    );
  }

  @override
  List<Object?> get props => [status, user, busy, errorKey];
}
