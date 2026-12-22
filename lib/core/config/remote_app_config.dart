import 'server_address.dart';

/// The app settings read from Firebase Remote Config. One field per
/// parameter; add a parameter by adding its key and field here.
class RemoteAppConfig {
  const RemoteAppConfig({this.serverBaseUrl, this.serverRejected = false});

  /// Parameter name in the Firebase console.
  static const serverBaseUrlKey = 'server_base_url';

  /// The server address, already checked. Null when the parameter is not set
  /// in the console, or when its value was refused ([serverRejected]).
  final String? serverBaseUrl;

  /// The parameter has a value that failed the check.
  final bool serverRejected;

  /// From the published values (parameter name → text). A parameter that is
  /// missing or empty counts as not set.
  factory RemoteAppConfig.fromValues(Map<String, String> values) {
    final raw = (values[serverBaseUrlKey] ?? '').trim();
    if (raw.isEmpty) return const RemoteAppConfig();
    final server = ServerAddress.parseRemote(raw);
    return RemoteAppConfig(serverBaseUrl: server, serverRejected: server == null);
  }
}

/// Where the published values come from (Firebase Remote Config in the app, a
/// fake in tests).
abstract class RemoteConfigSource {
  /// Fetches, activates and returns the published values. [force] skips the
  /// cache. Throws when the fetch fails.
  Future<Map<String, String>> fetch({required bool force});

  /// The values already on the phone, without a fetch.
  Future<Map<String, String>> current();

  /// Activates an update announced by [updates] and returns the values.
  Future<Map<String, String>> activate();

  /// Fires when new values are published while the app is open.
  Stream<void> get updates;
}
