import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/auth/auth_session.dart';
import '/core/errors/exceptions.dart';
import '/features/auth/domain/entities/app_user.dart';
import '/features/auth/domain/repositories/auth_repository.dart';
import 'auth_state.dart';

/// App-wide account session. The router's auth gate follows [state]; the
/// session coordinator starts/stops per-user features on sign-in/out.
class AuthCubit extends Cubit<AuthState> {
  AuthCubit(this._repo) : super(const AuthState()) {
    AuthSession.onUnauthorized = _onUnauthorized;
    AuthSession.onBlocked = () => signOut(reasonKey: 'account_blocked');
  }

  final AuthRepository _repo;

  bool get isGoogleSupported => _repo.isGoogleSupported;

  /// Guards against many parallel 401s each starting a re-auth.
  bool _reauthing = false;

  /// Startup: restore the stored session and confirm it with the server.
  Future<void> restore() async {
    final stored = await _repo.storedSession();
    if (stored == null) {
      // No token yet: maybe Google still remembers the account (reinstall).
      final silent = await _repo.signInSilently();
      if (silent != null) return _signedIn(silent.token, silent.user);
      return _signedOut();
    }

    AuthSession.token = stored.token;
    try {
      final user = await _repo.me();
      _signedIn(stored.token, user);
    } on ServerException catch (e) {
      if (e.statusCode == 401 || e.message == 'unauthenticated') {
        await _repo.clearLocal();
        AuthSession.token = null;
        final silent = await _repo.signInSilently();
        if (silent != null) return _signedIn(silent.token, silent.user);
        return _signedOut(reasonKey: 'session_expired');
      }
      if (e.message == 'account_blocked') {
        await _repo.clearLocal();
        AuthSession.token = null;
        return _signedOut(reasonKey: 'account_blocked');
      }
      // Offline / server down: open with the cached profile so downloaded
      // videos stay reachable; requests retry once the network is back.
      final cached = stored.user;
      if (cached != null) return _signedIn(stored.token, cached);
      _signedOut();
    }
  }

  Future<void> signInWithGoogle() async {
    if (state.busy) return;
    emit(state.copyWith(busy: true, clearError: true));
    try {
      final res = await _repo.signInWithGoogle();
      if (res == null) {
        emit(state.copyWith(busy: false)); // cancelled
        return;
      }
      _signedIn(res.token, res.user);
    } on ServerException catch (e) {
      emit(state.copyWith(busy: false, errorKey: e.message));
    } catch (_) {
      emit(state.copyWith(busy: false, errorKey: 'sign_in_failed'));
    }
  }

  Future<void> signOut({String? reasonKey}) async {
    try {
      await AuthSession.beforeSignOut?.call();
    } catch (_) {}
    await _repo.signOut();
    AuthSession.token = null;
    _signedOut(reasonKey: reasonKey);
  }

  /// A request came back 401: try one silent Google re-auth, else sign out.
  Future<void> _onUnauthorized() async {
    if (_reauthing || !state.isSignedIn) return;
    _reauthing = true;
    try {
      await _repo.clearLocal();
      AuthSession.token = null;
      final silent = await _repo.signInSilently();
      if (silent != null) {
        _signedIn(silent.token, silent.user);
      } else {
        await signOut(reasonKey: 'session_expired');
      }
    } finally {
      _reauthing = false;
    }
  }

  void _signedIn(String token, AppUser user) {
    AuthSession.token = token;
    emit(AuthState(status: AuthStatus.signedIn, user: user));
  }

  void _signedOut({String? reasonKey}) {
    emit(AuthState(status: AuthStatus.signedOut, errorKey: reasonKey));
  }

  @override
  Future<void> close() {
    AuthSession.onUnauthorized = null;
    AuthSession.onBlocked = null;
    return super.close();
  }
}
