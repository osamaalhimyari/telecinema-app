import '/logic/storage/key_value_storage.dart';
import '/logic/storage/shared_prefs_storage.dart';
import 'app_config.dart';

/// Which server address the app uses, and the strict check a value from
/// Firebase Remote Config must pass.
///
/// Precedence: debug `TC_TEST_SERVER` > a custom address typed in Settings >
/// the address from Remote Config (last saved copy) > the built-in default.
/// A Settings value that is only an old official address is not an override.
class ServerAddress {
  ServerAddress._();

  /// `--dart-define=TC_TEST_SERVER=…`; read in debug builds only.
  static const debugDefine = String.fromEnvironment('TC_TEST_SERVER');

  static final _allowedChars = RegExp(r'^[a-z0-9.:/\-]+$');
  static final _label = RegExp(r'^[a-z0-9]([a-z0-9\-]{0,61}[a-z0-9])?$');
  static final _digits = RegExp(r'^[0-9]+$');

  /// Checks an address that came from Remote Config and returns it in its
  /// plain form (`https://host` or `https://host:port`), or null when it is
  /// not acceptable: only https, a normal host name (no IP), and nothing else
  /// (no user, path, query or fragment).
  static String? parseRemote(String? raw) {
    if (raw == null) return null;
    final value = raw.trim().toLowerCase();
    if (value.isEmpty || value.length > 255) return null;
    if (!_allowedChars.hasMatch(value)) return null;
    if (!value.startsWith('https://')) return null;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https') return null;
    if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) return null;
    if (uri.path.isNotEmpty && uri.path != '/') return null;
    final host = uri.host;
    if (host.isEmpty || host.length > 253) return null;
    final labels = host.split('.');
    if (labels.length < 2 || !labels.every(_label.hasMatch)) return null;
    if (_digits.hasMatch(labels.last)) return null;
    if (uri.hasPort && (uri.port < 1 || uri.port > 65535)) return null;
    final port = uri.hasPort && uri.port != 443 ? ':${uri.port}' : '';
    return 'https://$host$port';
  }

  /// The debug server, or null (always null in release builds).
  static String? debugServer({required bool debugMode, String define = debugDefine}) =>
      debugMode && AppConfig.isValidUrl(define) ? AppConfig.normalizeUrl(define) : null;

  /// The address to use, from the already cleaned values.
  static String resolve({String? debug, String? manual, String? remote, required String builtIn}) =>
      debug ?? manual ?? remote ?? builtIn;

  /// The saved Remote Config address, checked again on every read.
  static String? savedRemote(KeyValueStorage storage) =>
      parseRemote(storage.getString(StorageKeys.remoteServerBaseUrl));

  /// The official server: the Remote Config address, else the built-in one.
  static String official(KeyValueStorage storage, {String builtIn = AppConfig.defaultBaseUrl}) =>
      savedRemote(storage) ?? builtIn;

  /// True when [url] is the official server now or was before (the built-in
  /// default, the Remote Config address, or one it replaced).
  static bool isOfficial(String url, KeyValueStorage storage, {String builtIn = AppConfig.defaultBaseUrl}) {
    final value = AppConfig.normalizeUrl(url).toLowerCase();
    return value == builtIn.toLowerCase() ||
        value == savedRemote(storage) ||
        (storage.getStringList(StorageKeys.retiredServerUrls) ?? const []).contains(value);
  }

  /// The custom address typed in Settings, or null when there is none or it is
  /// only an official address.
  static String? manual(KeyValueStorage storage, {String builtIn = AppConfig.defaultBaseUrl}) {
    final raw = storage.getString(StorageKeys.serverBaseUrl);
    if (raw == null || !AppConfig.isValidUrl(raw)) return null;
    if (isOfficial(raw, storage, builtIn: builtIn)) return null;
    return AppConfig.normalizeUrl(raw);
  }

  /// The address to use, from what is saved on the phone. Also used by code
  /// that runs without the app's services (a notification button).
  static String fromStorage(
    KeyValueStorage storage, {
    required bool debugMode,
    String builtIn = AppConfig.defaultBaseUrl,
    String define = debugDefine,
  }) => resolve(
    debug: debugServer(debugMode: debugMode, define: define),
    manual: manual(storage, builtIn: builtIn),
    remote: savedRemote(storage),
    builtIn: builtIn,
  );
}
