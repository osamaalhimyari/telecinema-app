import '../entities/app_user.dart';

/// Account session: Google sign-in exchanged for our API token, kept in secure
/// storage. Methods throw `ServerException` with a stable error key.
abstract class AuthRepository {
  /// Whether Google sign-in works on this platform.
  bool get isGoogleSupported;

  /// The stored session, if any (no network).
  Future<({String token, AppUser? user})?> storedSession();

  /// Interactive Google sign-in. Null when the user cancelled.
  Future<({String token, AppUser user})?> signInWithGoogle();

  /// Silent Google sign-in with the account already used on this device.
  /// Null when that isn't possible.
  Future<({String token, AppUser user})?> signInSilently();

  /// Reads the profile behind the current token (`GET /auth/me`).
  Future<AppUser> me();

  /// Ends the session on the server, signs out of Google and wipes storage.
  Future<void> signOut();

  /// Wipes the stored session without calling the server (token already dead).
  Future<void> clearLocal();
}
