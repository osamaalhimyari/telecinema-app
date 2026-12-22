import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '/core/config/firebase_remote_config_source.dart';
import '/core/config/server_address.dart';
import '/core/config/server_config_service.dart';
import '/firebase_options.dart';
import '/logic/storage/shared_prefs_storage.dart';

/// The "refresh your settings" push. It carries no settings: the app only
/// reads them again from Firebase Remote Config. Anything else in the message
/// is ignored, so a push can never point the app at another server.
class ConfigRefreshPush {
  ConfigRefreshPush._();

  /// Every install listens on this topic (no server work needed).
  static const topic = 'all';

  /// Custom data of the push: key `type`, value `config_refresh`.
  static const type = 'config_refresh';

  static bool matches(Map<String, dynamic> data) => data['type'] == type;

  /// The push arrived while the app is closed or in the background: reads
  /// Remote Config and saves the address, so the next launch starts on it.
  static Future<void> refreshInBackground() async {
    try {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      await ServerConfigService(
        storage: SharedPrefsStorage(prefs),
        source: FirebaseRemoteConfigSource(),
        debugServer: ServerAddress.debugServer(debugMode: kDebugMode),
      ).refresh(force: true);
    } catch (e) {
      debugPrint('Config refresh in background failed: $e');
    }
  }
}
