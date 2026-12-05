import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '/core/config/endpoints.dart';
import '/core/errors/exceptions.dart';

/// Wraps `google_sign_in` 7.x (`GoogleSignIn.instance`). Only hands back the
/// Google **ID token**; the server verifies it and issues our own API token.
///
/// Supported on Android, iOS and macOS. Windows/Linux have no plugin
/// implementation, and the web build needs Google's own rendered button, so
/// [isSupported] is false there and the login page says so.
class GoogleAuthDataSource {
  bool _initialized = false;

  static bool get isSupported {
    if (kIsWeb) return false;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.macOS => true,
      _ => false,
    };
  }

  Future<void> _ensureInit() async {
    if (_initialized) return;
    final isApple =
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
    await GoogleSignIn.instance.initialize(
      clientId: isApple && Endpoints.googleIosClientId.isNotEmpty
          ? Endpoints.googleIosClientId
          : null,
      serverClientId: Endpoints.googleServerClientId.isEmpty
          ? null
          : Endpoints.googleServerClientId,
    );
    _initialized = true;
  }

  /// Interactive sign-in (account picker). Returns null when the user cancels.
  Future<String?> signIn() async {
    if (!isSupported) throw const ServerException('google_not_supported');
    if (Endpoints.googleServerClientId.isEmpty &&
        defaultTargetPlatform == TargetPlatform.android) {
      throw const ServerException('google_not_configured');
    }
    try {
      await _ensureInit();
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const ServerException('sign_in_failed');
      }
      return idToken;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      debugPrint('Google sign-in failed: $e');
      throw ServerException('sign_in_failed', cause: e);
    }
  }

  /// Silent sign-in with the account already chosen on this device (no UI).
  /// Returns a fresh ID token, or null when that isn't possible.
  Future<String?> signInSilently() async {
    if (!isSupported) return null;
    try {
      await _ensureInit();
      final account = await GoogleSignIn.instance
          .attemptLightweightAuthentication();
      final idToken = account?.authentication.idToken;
      return (idToken == null || idToken.isEmpty) ? null : idToken;
    } catch (e) {
      debugPrint('Google silent sign-in failed: $e');
      return null;
    }
  }

  Future<void> signOut() async {
    if (!isSupported || !_initialized) return;
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      /* best-effort */
    }
  }
}
