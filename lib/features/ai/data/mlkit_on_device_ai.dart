import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import '/logic/storage/key_value_storage.dart';
import '../domain/on_device_ai.dart';

/// [OnDeviceAi] over the app's own Android channel (OnDeviceAi.kt). The
/// phone itself says whether it has the model; nothing is assumed from its
/// name or memory.
class MlKitOnDeviceAi implements OnDeviceAi {
  MlKitOnDeviceAi(this._storage, {MethodChannel? channel, DateTime Function()? clock, bool? android})
    : _channel = channel ?? const MethodChannel('telecinema/on_device_ai'),
      _now = clock ?? DateTime.now,
      _android = android ?? (!kIsWeb && Platform.isAndroid);

  final KeyValueStorage _storage;
  final MethodChannel _channel;
  final DateTime Function() _now;
  final bool _android;

  /// The admin switch as last read from the server (Admin → Settings → Moby
  /// on the phone). Off until the server says otherwise.
  static const switchKey = 'on_device_ai_on';

  /// How long one answer may take before the online model is asked instead.
  static const answerTimeout = Duration(seconds: 25);

  /// The phone is asked again about its model after this long.
  static const recheckAfter = Duration(minutes: 10);

  /// Longest text the phone's model is given (it reads about 3,000 words).
  static const maxChars = 12000;

  String? _lastStatus;
  DateTime? _checkedAt;

  bool get switchedOn => _storage.getBool(switchKey) ?? false;

  /// Saves the switch from the server's answer to the launch check.
  static Future<void> saveSwitch(KeyValueStorage storage, Object? features) async {
    if (features is! Map) return;
    final on = features['onDeviceAi'];
    if (on is bool) await storage.setBool(switchKey, on);
  }

  Future<String> _phoneStatus() async {
    final at = _checkedAt;
    final last = _lastStatus;
    if (last != null && at != null && _now().difference(at) < recheckAfter) return last;
    String status;
    try {
      status = await _channel.invokeMethod<String>('status').timeout(const Duration(seconds: 5)) ?? 'unavailable';
    } catch (_) {
      status = 'unavailable';
    }
    _lastStatus = status;
    _checkedAt = _now();
    return status;
  }

  @override
  Future<OnDeviceAiStatus> status() async {
    if (!switchedOn) return OnDeviceAiStatus.off;
    if (!_android) return OnDeviceAiStatus.unsupported;
    return switch (await _phoneStatus()) {
      'available' => OnDeviceAiStatus.ready,
      'downloadable' || 'downloading' => OnDeviceAiStatus.preparing,
      _ => OnDeviceAiStatus.unsupported,
    };
  }

  @override
  Future<String?> tryGenerate({required String system, required String prompt, bool json = false}) async {
    if (!switchedOn || !_android) return null;
    final phone = await _phoneStatus();
    if (phone == 'downloadable') {
      // Get the model for next time (Wi-Fi only); this question goes online.
      try {
        final started = await _channel.invokeMethod<String>('download');
        if (started == 'started') _lastStatus = 'downloading';
      } catch (_) {}
      return null;
    }
    if (phone != 'available') return null;
    final text = '$system\n\n$prompt';
    if (text.length > maxChars) return null;
    try {
      final raw = await _channel.invokeMethod<String>('generate', {'prompt': text}).timeout(answerTimeout);
      final answer = raw?.trim() ?? '';
      if (answer.isEmpty) return null;
      if (json && !_hasJsonObject(answer)) return null;
      return answer;
    } catch (_) {
      // Busy, over the phone's own limit, the app is in the background, or
      // the model went away: ask the phone about it again next time.
      _checkedAt = null;
      return null;
    }
  }

  static bool _hasJsonObject(String text) {
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) return false;
    try {
      return jsonDecode(text.substring(start, end + 1)) is Map;
    } on FormatException {
      return false;
    }
  }
}
