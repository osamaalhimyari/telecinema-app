import 'dart:convert';

import 'package:flutter/foundation.dart';

import '/core/network/api_client.dart';
import '/logic/storage/key_value_storage.dart';
import 'event_theme.dart';

/// Holds the event theme the admin switched on (Admin → Themes on the site).
///
/// The theme is kept on the phone, so it shows at once on the next launch. The
/// launch check (GET /app/version → `features.theme`) only carries the theme's
/// name; the theme itself is fetched (GET /theme) only when that name changes.
class EventThemeService extends ChangeNotifier {
  EventThemeService(
    this._storage, {
    Future<Map<String, dynamic>?> Function()? fetch,
  }) : _fetch = fetch {
    _theme = EventTheme.decode(_storage.getString(themeKey));
  }

  final KeyValueStorage _storage;
  final Future<Map<String, dynamic>?> Function()? _fetch;

  /// Kept across sign-out: the theme is the same for everyone.
  static const themeKey = 'event_theme';
  static const revisionKey = 'event_theme_revision';

  EventTheme? _theme;
  EventTheme? get theme => _theme;

  /// Reads `features` of the launch check. An older server (no `theme` key)
  /// changes nothing; null turns the theme off; a new name fetches the theme.
  Future<void> onLaunchCheck(Object? features) async {
    if (features is! Map || !features.containsKey('theme')) return;
    final revision = features['theme'];
    if (revision is! String || revision.isEmpty) {
      if (_theme == null && _storage.getString(revisionKey) == null) return;
      await _storage.remove(themeKey);
      await _storage.remove(revisionKey);
      _theme = null;
      notifyListeners();
      return;
    }
    if (revision == _storage.getString(revisionKey) && _theme != null) return;
    try {
      final data = await _fetch?.call();
      final theme = EventTheme.fromJson(data?['theme']);
      // Not readable (or switched off meanwhile): keep what is shown now and
      // ask again at the next launch.
      if (theme == null) return;
      await _storage.setString(themeKey, jsonEncode(data!['theme']));
      await _storage.setString(
        revisionKey,
        data['revision'] is String ? data['revision'] as String : revision,
      );
      _theme = theme;
      notifyListeners();
    } catch (_) {
      // Offline or a server error: the theme is not worth an error message.
    }
  }

  /// The real fetch, through the app's API client.
  static Future<Map<String, dynamic>?> Function() fetchWith(ApiClient client) =>
      () async {
        final res = await client.get('/theme');
        final data = res.data;
        return res.success && data is Map<String, dynamic> ? data : null;
      };
}
