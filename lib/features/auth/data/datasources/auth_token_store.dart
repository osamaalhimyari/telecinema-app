import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../domain/entities/app_user.dart';

/// Keeps the API token (and the last known profile, for an offline start) in
/// the platform keystore — never in shared_preferences.
class AuthTokenStore {
  AuthTokenStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _tokenKey = 'auth_token';
  static const _userKey = 'auth_user';

  Future<String?> readToken() => _safe(() => _storage.read(key: _tokenKey));

  Future<AppUser?> readUser() async {
    final raw = await _safe(() => _storage.read(key: _userKey));
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      return map is Map ? AppUser.fromJson(Map<String, dynamic>.from(map)) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String token, AppUser user) async {
    await _storage.write(key: _tokenKey, value: token);
    await _storage.write(key: _userKey, value: jsonEncode(user.toJson()));
  }

  Future<void> saveUser(AppUser user) =>
      _storage.write(key: _userKey, value: jsonEncode(user.toJson()));

  Future<void> clear() async {
    await _safe(() => _storage.delete(key: _tokenKey));
    await _safe(() => _storage.delete(key: _userKey));
  }

  /// A corrupted keystore entry (e.g. after an Android backup restore) must
  /// not crash startup — treat it as "no session".
  static Future<T?> _safe<T>(Future<T?> Function() op) async {
    try {
      return await op();
    } catch (_) {
      return null;
    }
  }
}
