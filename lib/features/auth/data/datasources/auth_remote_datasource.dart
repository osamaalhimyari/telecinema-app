import '/core/errors/exceptions.dart';
import '/core/network/api_client.dart';
import '../../domain/entities/app_user.dart';

/// `/api/auth/*` — exchanges a Google ID token for our own API token and
/// reads/ends the current session. Throws [ServerException].
abstract class AuthRemoteDataSource {
  Future<({String token, AppUser user})> signInWithGoogle(String idToken);
  Future<AppUser> me();
  Future<void> logout();
}

class AuthRemoteDataSourceImpl implements AuthRemoteDataSource {
  AuthRemoteDataSourceImpl(this._client);

  final ApiClient _client;

  @override
  Future<({String token, AppUser user})> signInWithGoogle(String idToken) async {
    final res = await _client.post('/auth/google', data: {'idToken': idToken});
    if (!res.success) throw ServerException(res.message ?? 'sign_in_failed');
    final data = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : {};
    final token = _token(data['token']);
    final user = data['user'];
    if (token == null || user is! Map) throw const ServerException('sign_in_failed');
    return (token: token, user: AppUser.fromJson(Map<String, dynamic>.from(user)));
  }

  @override
  Future<AppUser> me() async {
    final res = await _client.get('/auth/me');
    if (!res.success) throw ServerException(res.message ?? 'unauthenticated');
    final data = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : {};
    final user = data['user'] ?? data;
    if (user is! Map) throw const ServerException('unauthenticated');
    return AppUser.fromJson(Map<String, dynamic>.from(user));
  }

  @override
  Future<void> logout() async {
    await _client.post('/auth/logout');
  }

  /// The Adonis access-token guard serializes a token as `{ type, token, … }`;
  /// accept that shape or a bare string.
  static String? _token(dynamic raw) {
    if (raw is String && raw.isNotEmpty) return raw;
    if (raw is Map) {
      final t = raw['token']?.toString();
      if (t != null && t.isNotEmpty) return t;
    }
    return null;
  }
}
