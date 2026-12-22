import 'package:firebase_remote_config/firebase_remote_config.dart';

import 'remote_app_config.dart';

/// [RemoteConfigSource] on Firebase Remote Config. Every call throws when
/// Firebase did not start; the caller keeps the saved values then.
class FirebaseRemoteConfigSource implements RemoteConfigSource {
  /// How long a fetch may take.
  static const fetchTimeout = Duration(seconds: 8);

  /// Ordinary fetches reuse the cached values for this long.
  static const minimumFetchInterval = Duration(hours: 1);

  FirebaseRemoteConfig get _config => FirebaseRemoteConfig.instance;

  @override
  Future<Map<String, String>> fetch({required bool force}) async {
    final config = _config;
    await config.setConfigSettings(
      RemoteConfigSettings(
        fetchTimeout: fetchTimeout,
        minimumFetchInterval: force ? Duration.zero : minimumFetchInterval,
      ),
    );
    await config.fetchAndActivate();
    return _values(config);
  }

  @override
  Future<Map<String, String>> current() async {
    final config = _config;
    await config.ensureInitialized();
    return _values(config);
  }

  @override
  Future<Map<String, String>> activate() async {
    final config = _config;
    await config.activate();
    return _values(config);
  }

  @override
  Stream<void> get updates => _config.onConfigUpdated;

  /// Only values published in the console (no defaults are set in the app).
  Map<String, String> _values(FirebaseRemoteConfig config) => {
    for (final e in config.getAll().entries)
      if (e.value.source == ValueSource.valueRemote) e.key: e.value.asString(),
  };
}
