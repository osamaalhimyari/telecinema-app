import 'package:shared_preferences/shared_preferences.dart';

import 'key_value_storage.dart';

class SharedPrefsStorage implements KeyValueStorage {
  SharedPrefsStorage(this._prefs);

  final SharedPreferences _prefs;

  @override
  String? getString(String key) => _prefs.getString(key);

  @override
  Future<void> setString(String key, String value) => _prefs.setString(key, value);

  @override
  bool? getBool(String key) => _prefs.getBool(key);

  @override
  Future<void> setBool(String key, bool value) => _prefs.setBool(key, value);

  @override
  List<String>? getStringList(String key) => _prefs.getStringList(key);

  @override
  Future<void> setStringList(String key, List<String> value) =>
      _prefs.setStringList(key, value);

  @override
  Future<void> remove(String key) => _prefs.remove(key);

  @override
  Set<String> keys() => _prefs.getKeys();
}

/// Well-known storage keys, centralized so they cannot drift.
class StorageKeys {
  StorageKeys._();
  static const displayName = 'display_name';
  static const deviceId = 'device_id';
  static const serverBaseUrl = 'server_base_url';
  static const favorites = 'favorites';
  static const recentSlugs = 'recent_slugs';

  /// The server-driven reaction catalogue (emojis + vibration patterns), cached
  /// as the raw JSON of `GET /api/emojis` so the palette works offline.
  static const emojiCatalog = 'emoji_catalog';

  /// The shared soundboard's clip *list* (not its audio — that lives on disk in
  /// `MemeFileStore`), cached as the raw JSON of `GET /api/memes`.
  static const memeLibrary = 'meme_library';
  /// The group last picked in Create Room — preselected next time.
  static const lastGroupId = 'last_group_id';

  /// When the release-alerts list was last opened (ISO time).
  static const releasesSeenAt = 'releases_seen_at';

  /// Room volume on this device: video 0..1, voice call 0..2.
  static const videoVolume = 'video_volume';
  static const voiceVolume = 'voice_volume';

  /// Subtitles on this device: hidden or shown, and the background behind them.
  static const subtitleHidden = 'subtitle_hidden';
  static const subtitleBackground = 'subtitle_background';

  /// Prefixes of keys that belong to the signed-in account, wiped on sign-out
  /// so a second account on the same device starts clean.
  static const perUserPrefixes = ['room_unlocked_', 'bookmarks_'];
  static const perUserKeys = [favorites, recentSlugs, lastGroupId, releasesSeenAt];

  static String roomUnlocked(String slug) => 'room_unlocked_$slug';
  static String bookmarks(String slug) => 'bookmarks_$slug';
}
