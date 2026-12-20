import 'dart:async';

import 'package:flutter/services.dart';

/// Links for the Downloads page from Android (`ShareInbox.kt`): a link shared
/// while signed out (the share window downloads directly when signed in), or
/// [openDownloads] from a download notification. The router's sign-in gate
/// holds it while signed out and opens it after.
class ShareInService {
  ShareInService({required this.onLink});

  final void Function(String url) onLink;

  /// Sent by a download notification: open the Downloads page.
  static const openDownloads = 'telecinema://downloads';
  static const _channel = MethodChannel('telecinema/share_in');

  /// Takes a link shared before the app started, then listens for more.
  void start() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') await _take();
    });
    unawaited(_take());
  }

  Future<void> _take() async {
    try {
      final url = await _channel.invokeMethod<String>('take');
      if (url != null && url.isNotEmpty) onLink(url);
    } on MissingPluginException {
      // Not Android: nothing is ever shared in.
    } catch (_) {}
  }
}
