import '/core/config/app_config.dart';
import '/core/device/device_approval.dart';

/// Process-wide holder for the signed-in user's API token, mirroring
/// [DeviceIdHolder]. The network interceptor, the socket handshake and the
/// media player read it from here, so none of them need a constructor
/// dependency on the auth feature. Written only by `AuthCubit`.
class AuthSession {
  AuthSession._();

  /// The current Bearer token, or null when signed out.
  static String? token;

  /// Called by the API client when the server answers `401` to an
  /// authenticated request (token expired or revoked). `AuthCubit` wires this
  /// to a single silent re-auth attempt, then sign-out.
  static void Function()? onUnauthorized;

  /// Awaited by `AuthCubit.signOut` while the token is still valid (the push
  /// service unregisters this device here).
  static Future<void> Function()? beforeSignOut;

  /// Called when the server answers `403 account_blocked`.
  static void Function()? onBlocked;

  /// `Authorization` header for our own server, or empty when signed out.
  static Map<String, String> get headers {
    final t = token;
    return (t == null || t.isEmpty) ? const {} : {'Authorization': 'Bearer $t'};
  }

  /// Socket.IO handshake payload (`socket.handshake.auth` on the server).
  static Map<String, dynamic> get socketAuth {
    final t = token;
    // The device's ids ride along for device approval (Admin → Devices).
    return {if (t != null && t.isNotEmpty) 'token': t, ...DeviceApproval.socketAuth};
  }

  /// Headers for a media/download request to [url]: the Bearer token only when
  /// [url] points at our own server. Third-party origins (live-TV, the local
  /// torrent engine, `file://`) never receive the token.
  static Map<String, String>? headersFor(String url) {
    if (!isOwnServer(url)) return null;
    // With the device's ids, for device approval (Admin → Devices).
    final h = {...headers, ...DeviceApproval.headers};
    return h.isEmpty ? null : h;
  }

  static bool isOwnServer(String url) {
    final base = AppConfig.baseUrl;
    return base.isNotEmpty && url.startsWith(base);
  }
}
