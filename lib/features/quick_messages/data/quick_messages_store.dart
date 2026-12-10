import 'dart:async';

import 'package:flutter/foundation.dart';

import '/core/network/api_client.dart';
import '/logic/storage/key_value_storage.dart';

/// Short texts the user saved once to send to any room with one press.
///
/// One list per account, synced with `GET/PUT /api/quick-messages` and cached
/// on this device per user id, announced through [ChangeNotifier] so the chat
/// composers and the settings editor stay in step without their own state.
///
/// Sync rules:
/// * Sign-in shows the cached list at once, then loads the server's.
/// * The first sync of a user on this device merges the device's list into
///   the account (server items first, then local ones not already there).
///   After that the server list wins, unless local edits are still waiting.
/// * Every add / edit / delete PUTs the whole list (debounced). Offline edits
///   stay cached, flagged as pending, and are PUT on the next success.
/// * Signed out, the list is empty; another account never sees this one's.
class QuickMessagesStore extends ChangeNotifier {
  QuickMessagesStore(this._storage, this._api);

  /// The pre-accounts device list. Claimed by the first account that syncs on
  /// this device, then removed so a second account doesn't inherit it.
  static const _legacyKey = 'quick_messages';
  static String _cacheKey(int uid) => 'quick_messages_u$uid';
  static String _syncedKey(int uid) => 'quick_messages_synced_$uid';
  static String _pendingKey(int uid) => 'quick_messages_pending_$uid';

  static const maxLength = 200;
  static const maxItems = 100;
  static const _debounce = Duration(milliseconds: 500);
  static const _retryMin = Duration(seconds: 15);
  static const _retryMax = Duration(minutes: 5);

  final KeyValueStorage _storage;
  final ApiClient _api;

  List<String> _items = <String>[];
  int? _userId;

  /// Bumped on every local change, so a response that raced an edit is not
  /// allowed to overwrite it.
  int _revision = 0;
  bool _syncing = false;
  Timer? _debounceTimer;
  Timer? _retryTimer;
  Duration _retryDelay = _retryMin;

  List<String> get items => List.unmodifiable(_items);

  static String _clean(String text) {
    final t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length > maxLength ? t.substring(0, maxLength) : t;
  }

  // ---------------------------------------------------------------- session

  /// Called by the session coordinator when [userId] signs in.
  void onSignedIn(int userId) {
    _cancelTimers();
    _userId = userId;
    _revision++;
    var cached = _storage.getStringList(_cacheKey(userId)) ?? const <String>[];
    // Never synced on this device: claim the device's pre-accounts list.
    final legacy = _storage.getStringList(_legacyKey);
    if (_storage.getBool(_syncedKey(userId)) != true && legacy != null) {
      cached = _merge(cached, legacy);
      _storage.setStringList(_cacheKey(userId), cached);
      _storage.remove(_legacyKey);
    }
    _items = List<String>.of(cached);
    notifyListeners();
    _sync();
  }

  /// Called on sign-out: forgets the in-memory list. The user's cache (and any
  /// pending edits) stay keyed by their id for their next sign-in.
  void onSignedOut() {
    _cancelTimers();
    _userId = null;
    _revision++;
    _items = <String>[];
    notifyListeners();
  }

  // ---------------------------------------------------------------- editing

  /// Adds [text]; false when it is empty, already saved, or the list is full.
  bool add(String text) {
    final t = _clean(text);
    if (t.isEmpty || _items.contains(t) || _items.length >= maxItems) {
      return false;
    }
    _items.add(t);
    _changed();
    return true;
  }

  /// Replaces the message at [index]; false when the new text is empty or
  /// equals another saved message.
  bool update(int index, String text) {
    final t = _clean(text);
    if (t.isEmpty || index < 0 || index >= _items.length) return false;
    final other = _items.indexOf(t);
    if (other >= 0 && other != index) return false;
    _items[index] = t;
    _changed();
    return true;
  }

  void removeAt(int index) {
    if (index < 0 || index >= _items.length) return;
    _items.removeAt(index);
    _changed();
  }

  void _changed() {
    _revision++;
    final uid = _userId;
    if (uid != null) {
      _storage.setStringList(_cacheKey(uid), _items);
      _storage.setBool(_pendingKey(uid), true);
      _retryTimer?.cancel();
      _debounceTimer?.cancel();
      _debounceTimer = Timer(_debounce, _sync);
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------- sync

  /// One pass: GET (merge on first sync), then PUT when the local list must
  /// win. On failure keeps everything local and schedules a retry.
  Future<void> _sync() async {
    final uid = _userId;
    if (uid == null) return;
    if (_syncing) {
      // A pass is running; it re-checks the pending flag when it finishes.
      return;
    }
    _syncing = true;
    var ok = false;
    try {
      final firstSync = _storage.getBool(_syncedKey(uid)) != true;
      final pending = _storage.getBool(_pendingKey(uid)) == true;
      final rev = _revision;

      List<String> target;
      if (firstSync) {
        final server = await _get();
        if (_userId != uid) return;
        target = _merge(server, _items);
      } else if (pending) {
        // Edits made here (maybe offline) are newer than the server's copy.
        target = List<String>.of(_items);
      } else {
        final server = await _get();
        if (_userId != uid) return;
        if (_revision == rev) _apply(uid, server);
        ok = true;
        return;
      }

      final saved = await _put(target);
      if (_userId != uid) return;
      if (firstSync) await _storage.setBool(_syncedKey(uid), true);
      if (_revision == rev) {
        // Nothing changed meanwhile: adopt the server's cleaned list.
        _apply(uid, saved);
        await _storage.remove(_pendingKey(uid));
      } else if (firstSync) {
        // Edited during the merge: fold the merge in; the edit is still
        // pending and goes up on the next pass.
        _items = _merge(saved, _items);
        await _storage.setStringList(_cacheKey(uid), _items);
        notifyListeners();
      }
      ok = true;
    } catch (_) {
      // Offline / server error: local list and pending flag stay as they are.
    } finally {
      _syncing = false;
      if (_userId == uid) {
        _afterPass(uid, ok);
      } else if (_userId != null) {
        // Another account signed in while this pass ran (its own first pass
        // was skipped): start it now.
        scheduleMicrotask(_sync);
      }
    }
  }

  void _afterPass(int uid, bool ok) {
    if (!ok) {
      _retryTimer?.cancel();
      _retryTimer = Timer(_retryDelay, _sync);
      final next = _retryDelay * 2;
      _retryDelay = next > _retryMax ? _retryMax : next;
      return;
    }
    _retryDelay = _retryMin;
    // Edits that arrived during the pass, with no PUT already queued.
    final pending = _storage.getBool(_pendingKey(uid)) == true;
    if (pending && !(_debounceTimer?.isActive ?? false)) {
      _debounceTimer = Timer(_debounce, _sync);
    }
  }

  void _apply(int uid, List<String> list) {
    _storage.setStringList(_cacheKey(uid), list);
    if (listEquals(list, _items)) return;
    _items = List<String>.of(list);
    notifyListeners();
  }

  Future<List<String>> _get() async {
    final res = await _api.get('/quick-messages');
    if (!res.success) throw StateError(res.message ?? 'quick_messages_get');
    return _parse(res.data);
  }

  Future<List<String>> _put(List<String> list) async {
    final res = await _api.put('/quick-messages', data: {'items': list});
    if (!res.success) throw StateError(res.message ?? 'quick_messages_put');
    return _parse(res.data);
  }

  static List<String> _parse(dynamic data) {
    final raw = data is Map ? data['items'] : data;
    if (raw is! List) return <String>[];
    return raw.map((e) => e?.toString() ?? '').where((s) => s.isNotEmpty).toList();
  }

  /// [first] in order, then the items of [second] not already in it.
  static List<String> _merge(List<String> first, List<String> second) {
    final out = <String>[];
    for (final s in [...first, ...second]) {
      final t = _clean(s);
      if (t.isNotEmpty && !out.contains(t) && out.length < maxItems) out.add(t);
    }
    return out;
  }

  void _cancelTimers() {
    _debounceTimer?.cancel();
    _retryTimer?.cancel();
    _debounceTimer = null;
    _retryTimer = null;
    _retryDelay = _retryMin;
  }

  @override
  void dispose() {
    _cancelTimers();
    super.dispose();
  }
}
