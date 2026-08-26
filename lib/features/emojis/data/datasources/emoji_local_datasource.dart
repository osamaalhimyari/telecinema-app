import 'dart:convert';

import 'package:flutter/foundation.dart';

import '/logic/storage/key_value_storage.dart';
import '/logic/storage/shared_prefs_storage.dart';
import '../../domain/entities/emoji_catalog.dart';
import '../models/emoji_catalog_model.dart';

/// On-device copy of the reaction catalogue, so the palette and its vibrations
/// are ready before the first frame and survive being offline.
abstract class EmojiLocalDataSource {
  /// The cached catalogue, or null if nothing has been stored (or it is corrupt).
  EmojiCatalog? read();

  Future<void> write(EmojiCatalog catalog);
}

class EmojiLocalDataSourceImpl implements EmojiLocalDataSource {
  EmojiLocalDataSourceImpl(this._storage);

  final KeyValueStorage _storage;

  @override
  EmojiCatalog? read() {
    final raw = _storage.getString(StorageKeys.emojiCatalog);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final catalog = EmojiCatalogModel.fromJson(decoded);
      return catalog.isEmpty ? null : catalog;
    } catch (e) {
      // A cache written by an older/newer build shouldn't brick the palette —
      // drop it and let the next fetch repopulate.
      debugPrint('emoji cache unreadable, discarding: $e');
      return null;
    }
  }

  @override
  Future<void> write(EmojiCatalog catalog) async {
    try {
      await _storage.setString(
        StorageKeys.emojiCatalog,
        jsonEncode(EmojiCatalogModel.toJson(catalog)),
      );
    } catch (e) {
      // Caching is an optimization; failing to persist must not fail the fetch.
      debugPrint('emoji cache write failed: $e');
    }
  }
}
