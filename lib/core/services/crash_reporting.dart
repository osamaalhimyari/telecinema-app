import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

/// Crash reports (Firebase Crashlytics). Call once, right after
/// `Firebase.initializeApp` succeeded.
///
/// Uncaught Flutter errors and uncaught async errors are sent as fatal
/// reports. Nothing is sent from debug builds. No account email or name is
/// attached to a report. Android / iOS only; a no-op elsewhere. Never throws.
Future<void> initCrashReporting() async {
  if (kIsWeb) return;
  if (defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS) return;
  try {
    final crashlytics = FirebaseCrashlytics.instance;
    await crashlytics.setCrashlyticsCollectionEnabled(!kDebugMode);
    FlutterError.onError = crashlytics.recordFlutterFatalError;
    PlatformDispatcher.instance.onError = (error, stack) {
      crashlytics.recordError(error, stack, fatal: true);
      return true;
    };
  } catch (e) {
    debugPrint('Crash reporting disabled: $e');
  }
}
