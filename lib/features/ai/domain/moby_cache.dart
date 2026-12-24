import 'dart:convert';

import '/logic/storage/key_value_storage.dart';

/// Moby's answers kept on this phone, so asking the same thing again does not
/// spend the AI quota. One entry per question (with everything that was sent
/// with it): a changed page, taste or wording is a different entry.
class MobyCache {
  MobyCache(this._storage, {DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final KeyValueStorage _storage;
  final DateTime Function() _now;

  static const storageKey = 'moby_cache';

  /// Most answers kept; the oldest go first.
  static const maxEntries = 60;

  /// Longest answer kept.
  static const maxChars = 4000;

  Map<String, dynamic> _read() {
    try {
      final decoded = jsonDecode(_storage.getString(storageKey) ?? '');
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  /// The stored answer for [question] when it is younger than [maxAge].
  String? get(String question, Duration maxAge) {
    final entry = _read()[keyOf(question)];
    if (entry is! List || entry.length != 2 || entry[0] is! int || entry[1] is! String) return null;
    final at = DateTime.fromMillisecondsSinceEpoch(entry[0] as int);
    final age = _now().difference(at);
    if (age.isNegative || age >= maxAge) return null;
    return entry[1] as String;
  }

  void put(String question, String answer) {
    if (answer.trim().isEmpty || answer.length > maxChars) return;
    final all = _read();
    all[keyOf(question)] = [_now().millisecondsSinceEpoch, answer];
    if (all.length > maxEntries) {
      final oldest = all.keys.toList()
        ..sort((a, b) => _time(all[a]).compareTo(_time(all[b])));
      for (final key in oldest.take(all.length - maxEntries)) {
        all.remove(key);
      }
    }
    _storage.setString(storageKey, jsonEncode(all));
  }

  static int _time(Object? entry) => entry is List && entry.isNotEmpty && entry[0] is int ? entry[0] as int : 0;

  /// A short fixed-size key for a long text (FNV-1a, two passes).
  static String keyOf(String text) {
    var a = 0x811c9dc5;
    var b = 0x01000193;
    for (final byte in utf8.encode(text)) {
      a = ((a ^ byte) * 0x01000193) & 0xffffffff;
      b = ((b + byte) * 0x85ebca6b ^ (b >> 13)) & 0xffffffff;
    }
    return '${a.toRadixString(16)}${b.toRadixString(16)}-${text.length}';
  }
}
