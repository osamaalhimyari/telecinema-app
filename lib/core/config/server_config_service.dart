import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '/logic/storage/key_value_storage.dart';
import '/logic/storage/shared_prefs_storage.dart';
import 'app_config.dart';
import 'remote_app_config.dart';
import 'server_address.dart';

/// Answers true when [baseUrl] is a running TeleCinema server.
typedef ServerProbe = Future<bool> Function(String baseUrl);

/// Keeps the server address up to date from Firebase Remote Config.
///
/// * Start-up uses what is saved on the phone ([applySaved], no network).
/// * [refresh] then asks Remote Config in the background; [recover] does the
///   same when the server cannot be reached.
/// * A new address is used only after it passes [ServerAddress.parseRemote]
///   and answers the app's public version check ([probeServer]); otherwise
///   the old one stays.
/// * The address is never taken from anything else (a push only asks for a
///   refresh).
class ServerConfigService {
  ServerConfigService({
    required KeyValueStorage storage,
    required RemoteConfigSource source,
    ServerProbe probe = probeServer,
    this.builtIn = AppConfig.defaultBaseUrl,
    String? debugServer,
    DateTime Function()? now,
    this.pendingRetryDelay = const Duration(minutes: 1),
  }) : _storage = storage,
       _source = source,
       _probe = probe,
       _debugServer = debugServer,
       _now = now ?? DateTime.now;

  /// A forced fetch after a failed connection is tried at most this often
  /// when the last one worked, and [retryAfterFailure] when it did not. A new
  /// address that does not answer yet is asked again at [retryAfterFailure]
  /// at most, without a new fetch.
  static const recoverInterval = Duration(minutes: 15);
  static const retryAfterFailure = Duration(seconds: 30);
  static const fetchTimeout = Duration(seconds: 10);

  final KeyValueStorage _storage;
  final RemoteConfigSource _source;
  final ServerProbe _probe;
  final String? _debugServer;
  final DateTime Function() _now;

  /// The address compiled into the app.
  final String builtIn;

  /// First wait before a new address that did not answer is asked again by
  /// itself; doubles each time, up to 30 minutes.
  final Duration pendingRetryDelay;

  /// Called after [AppConfig.baseUrl] changed (reconnect the socket, …).
  final List<void Function(String baseUrl)> onSwitched = [];

  /// Called once per run when the custom server from Settings stopped
  /// answering while the official one works.
  void Function()? onCustomServerDown;

  StreamSubscription<void>? _updates;
  Future<bool>? _refreshing;
  bool _refreshingForced = false;
  String? _pending;
  DateTime? _lastProbe;
  Timer? _pendingTimer;
  int _pendingTries = 0;
  Future<bool>? _recovering;
  DateTime? _lastForcedOk;
  DateTime? _lastForcedTry;
  bool _customDownTold = false;

  /// The official server: Remote Config (saved copy), else the built-in one.
  String get official => ServerAddress.official(_storage, builtIn: builtIn);

  /// The custom server typed in Settings, or null.
  String? get manual => ServerAddress.manual(_storage, builtIn: builtIn);

  /// The address the app should use now.
  String get resolved => ServerAddress.resolve(
    debug: _debugServer,
    manual: manual,
    remote: ServerAddress.savedRemote(_storage),
    builtIn: builtIn,
  );

  /// Start-up, before the network layer is built: uses the saved values only.
  /// Drops a Settings value that is just an old official address.
  Future<void> applySaved() async {
    final raw = _storage.getString(StorageKeys.serverBaseUrl);
    if (raw != null && manual == null) {
      await _storage.remove(StorageKeys.serverBaseUrl);
    }
    AppConfig.baseUrl = resolved;
  }

  /// Listens for values published while the app is open, and checks once now.
  void start() {
    if (_debugServer != null) return;
    try {
      _updates ??= _source.updates.listen(
        (_) => _guard(() async => _evaluate(await _source.activate())),
        onError: (Object e) => debugPrint('Remote config updates stopped: $e'),
      );
    } catch (e) {
      debugPrint('Remote config updates unavailable: $e');
    }
    unawaited(refresh());
  }

  /// Fetches the published values and switches server when they changed.
  /// Never throws; returns true when the address in use changed.
  Future<bool> refresh({bool force = false}) {
    if (_debugServer != null) return Future.value(false);
    final running = _refreshing;
    if (running != null) {
      if (!force || _refreshingForced) return running;
      // A cached answer is not enough for a forced call: fetch after it.
      return running.then((changed) async => await refresh(force: true) || changed);
    }
    _refreshingForced = force;
    return _refreshing = _guard(() => _load(force: force)).whenComplete(() => _refreshing = null);
  }

  /// The server could not be reached: checks Remote Config again (not more
  /// often than the limits above). Returns true when the address changed, so
  /// the caller can retry.
  Future<bool> recover() {
    if (_debugServer != null) return Future.value(false);
    return _recovering ??= _recover().whenComplete(() => _recovering = null);
  }

  /// "Use the official server" from the custom-server notice.
  Future<void> useOfficial() async {
    await _storage.remove(StorageKeys.serverBaseUrl);
    _apply();
  }

  Future<void> dispose() async {
    _pendingTimer?.cancel();
    await _updates?.cancel();
  }

  /// Fetches and evaluates. When the fetch fails (no network, or Firebase
  /// limits the calls), the values already on the phone are still looked at.
  Future<bool> _load({required bool force}) async {
    Map<String, String> values;
    var fetched = true;
    try {
      values = await _source.fetch(force: force).timeout(fetchTimeout);
      if (force) _lastForcedOk = _now();
    } catch (e) {
      debugPrint('Remote config fetch failed: $e');
      fetched = false;
      values = await _source.current();
    }
    return _evaluate(values, fetched: fetched);
  }

  Future<bool> _recover() async {
    final before = AppConfig.baseUrl;
    final now = _now();
    final okAgo = _lastForcedOk == null ? null : now.difference(_lastForcedOk!);
    final tryAgo = _lastForcedTry == null ? null : now.difference(_lastForcedTry!);
    final allowed =
        (okAgo == null || okAgo >= recoverInterval) && (tryAgo == null || tryAgo >= retryAfterFailure);
    if (allowed) {
      _lastForcedTry = now;
      await _guard(() => _load(force: true));
      unawaited(_checkCustomServer());
    } else if (_pending != null &&
        (_lastProbe == null || now.difference(_lastProbe!) >= retryAfterFailure)) {
      // The published address did not answer before: ask it again.
      await _guard(() => _consider(_pending!));
    }
    return AppConfig.baseUrl != before;
  }

  /// A custom server is never replaced silently: the user is told once when
  /// it is down and the official one answers.
  Future<void> _checkCustomServer() async {
    final custom = manual;
    if (custom == null || _customDownTold || onCustomServerDown == null) return;
    try {
      if (await _probe(custom)) return;
      if (!await _probe(official)) return;
    } catch (_) {
      return;
    }
    if (manual != custom) return;
    _customDownTold = true;
    onCustomServerDown?.call();
  }

  Future<bool> _evaluate(Map<String, String> values, {bool fetched = true}) async {
    final config = RemoteAppConfig.fromValues(values);
    if (config.serverRejected) {
      debugPrint('Remote config: server address refused, keeping $official');
      return false;
    }
    // Parameter removed in the console → back to the built-in address. Only
    // a real fetch can say that it was removed.
    if (config.serverBaseUrl == null && !fetched) return false;
    return _consider(config.serverBaseUrl ?? builtIn);
  }

  /// Moves the official server to [candidate] when it answers.
  Future<bool> _consider(String candidate) async {
    final current = official;
    if (candidate != current) {
      _lastProbe = _now();
      if (!await _probe(candidate)) {
        debugPrint('Remote config: $candidate does not answer, keeping $current');
        _pending = candidate;
        _schedulePending();
        return false;
      }
      final retired = {...?_storage.getStringList(StorageKeys.retiredServerUrls), current.toLowerCase()}
        ..remove(candidate);
      await _storage.setStringList(StorageKeys.retiredServerUrls, retired.toList());
      if (candidate == builtIn) {
        await _storage.remove(StorageKeys.remoteServerBaseUrl);
      } else {
        await _storage.setString(StorageKeys.remoteServerBaseUrl, candidate);
      }
    }
    _pending = null;
    _pendingTries = 0;
    _pendingTimer?.cancel();
    _pendingTimer = null;
    return _apply();
  }

  /// Asks a published address that did not answer again later, by itself.
  void _schedulePending() {
    if (_pendingTimer != null) return;
    var delay = pendingRetryDelay * (1 << _pendingTries.clamp(0, 5));
    if (delay > const Duration(minutes: 30)) delay = const Duration(minutes: 30);
    _pendingTries++;
    _pendingTimer = Timer(delay, () {
      _pendingTimer = null;
      final candidate = _pending;
      if (candidate != null) _guard(() => _consider(candidate));
    });
  }

  bool _apply() {
    final next = resolved;
    if (next == AppConfig.baseUrl) return false;
    AppConfig.baseUrl = next;
    for (final listener in List.of(onSwitched)) {
      listener(next);
    }
    return true;
  }

  Future<bool> _guard(Future<bool> Function() run) async {
    try {
      return await run();
    } catch (e) {
      debugPrint('Remote config refresh failed: $e');
      return false;
    }
  }
}

/// Asks [baseUrl] for the app's public version check (`GET /api/app/version`,
/// the same call the updater makes) without the login token or device ids.
/// Guards against a mistyped or not-yet-running address.
Future<bool> probeServer(String baseUrl) async {
  final client = http.Client();
  try {
    final request = http.Request(
      'GET',
      Uri.parse('$baseUrl/api/app/version?versionCode=0&platform=android'),
    )
      ..followRedirects = false
      ..headers['Accept'] = 'application/json';
    final response = await http.Response.fromStream(
      await client.send(request).timeout(const Duration(seconds: 10)),
    ).timeout(const Duration(seconds: 10));
    return isVersionAnswer(response.statusCode, response.body);
  } catch (_) {
    return false;
  } finally {
    client.close();
  }
}

/// True for the answer of `GET /api/app/version`.
bool isVersionAnswer(int statusCode, String body) {
  if (statusCode != 200) return false;
  try {
    final json = jsonDecode(body);
    if (json is! Map || json['success'] != true) return false;
    final data = json['data'];
    return data is Map && data.containsKey('updateAvailable');
  } catch (_) {
    return false;
  }
}
