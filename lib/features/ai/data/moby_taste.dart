import 'dart:convert';

import '/core/network/api_client.dart';
import '/logic/storage/key_value_storage.dart';

/// What the signed-in user watched (titles only), for Moby's suggestions.
/// Asked from the server once a day and kept on the phone in between, so a
/// question to Moby does not cost a request to the server.
class MobyTaste {
  MobyTaste(this._api, this._storage, {DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final ApiClient _api;
  final KeyValueStorage _storage;
  final DateTime Function() _now;

  static const storageKey = 'moby_watched';
  static const maxAge = Duration(hours: 24);

  /// After a failed request the server is not asked again for this long.
  static const retryAfter = Duration(minutes: 30);

  /// Most titles kept.
  static const maxTitles = 20;

  Future<List<String>>? _loading;

  ({DateTime at, List<String> titles})? _stored() {
    try {
      final decoded = jsonDecode(_storage.getString(storageKey) ?? '');
      if (decoded is! Map || decoded['at'] is! int || decoded['titles'] is! List) return null;
      return (
        at: DateTime.fromMillisecondsSinceEpoch(decoded['at'] as int),
        titles: [for (final t in decoded['titles'] as List) '$t'],
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _save(List<String> titles, DateTime at) =>
      _storage.setString(storageKey, jsonEncode({'at': at.millisecondsSinceEpoch, 'titles': titles}));

  /// The titles watched, most recent first. Never throws: without a network
  /// the last list (or none) is used.
  Future<List<String>> watched() {
    final stored = _stored();
    if (stored != null) {
      final age = _now().difference(stored.at);
      if (!age.isNegative && age < maxAge) return Future.value(stored.titles);
    }
    return _loading ??= _fetch(stored?.titles ?? const []).whenComplete(() => _loading = null);
  }

  Future<List<String>> _fetch(List<String> fallback) async {
    try {
      final res = await _api.get('/auth/watched').timeout(const Duration(seconds: 6));
      final raw = res.success && res.data is Map ? (res.data as Map)['titles'] : null;
      if (raw is! List) throw const FormatException('no titles');
      final titles = [for (final t in raw.take(maxTitles)) '$t'.trim()].where((t) => t.isNotEmpty).toList();
      await _save(titles, _now());
      return titles;
    } catch (_) {
      // Keep what we had, and wait before asking again.
      await _save(fallback, _now().subtract(maxAge - retryAfter));
      return fallback;
    }
  }
}
