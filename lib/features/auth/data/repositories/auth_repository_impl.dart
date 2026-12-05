import '/core/auth/auth_session.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/repositories/auth_repository.dart';
import '../datasources/auth_remote_datasource.dart';
import '../datasources/auth_token_store.dart';
import '../datasources/google_auth_datasource.dart';

class AuthRepositoryImpl implements AuthRepository {
  AuthRepositoryImpl(this._remote, this._google, this._store);

  final AuthRemoteDataSource _remote;
  final GoogleAuthDataSource _google;
  final AuthTokenStore _store;

  @override
  bool get isGoogleSupported => GoogleAuthDataSource.isSupported;

  @override
  Future<({String token, AppUser? user})?> storedSession() async {
    final token = await _store.readToken();
    if (token == null || token.isEmpty) return null;
    return (token: token, user: await _store.readUser());
  }

  @override
  Future<({String token, AppUser user})?> signInWithGoogle() async {
    final idToken = await _google.signIn();
    if (idToken == null) return null;
    return _exchange(idToken);
  }

  @override
  Future<({String token, AppUser user})?> signInSilently() async {
    final idToken = await _google.signInSilently();
    if (idToken == null) return null;
    try {
      return await _exchange(idToken);
    } catch (_) {
      return null;
    }
  }

  Future<({String token, AppUser user})> _exchange(String idToken) async {
    final res = await _remote.signInWithGoogle(idToken);
    await _store.save(res.token, res.user);
    return res;
  }

  @override
  Future<AppUser> me() async {
    final user = await _remote.me();
    await _store.saveUser(user);
    return user;
  }

  @override
  Future<void> signOut() async {
    if (AuthSession.token != null) {
      try {
        await _remote.logout();
      } catch (_) {
        /* the token is dropped locally either way */
      }
    }
    await _google.signOut();
    await _store.clear();
  }

  @override
  Future<void> clearLocal() => _store.clear();
}
