import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'device_identity.dart';

/// What the server said about this device: waiting for approval, or blocked.
class DeviceGateInfo {
  const DeviceGateInfo({required this.blocked, this.code});

  final bool blocked;

  /// Short code the admin sees beside this device (Admin → Devices).
  final String? code;
}

/// Device approval (Settings → Devices on the site). The app sends the phone's
/// own id with every request and room connection; when the server answers
/// `device_pending` / `device_blocked`, [gate] is set and `DeviceGate` covers
/// the app until the device is let in.
class DeviceApproval {
  DeviceApproval._();

  static const _channel = MethodChannel('telecinema/device_info');

  /// Null while the device is allowed in.
  static final ValueNotifier<DeviceGateInfo?> gate = ValueNotifier<DeviceGateInfo?>(null);

  /// The phone's own id (the same after a reinstall); null when unavailable,
  /// and the server then goes by the older `X-Device-Id`.
  static String? hardwareKey;
  static String? deviceName;

  /// Called when the device is let in again (the room connection reconnects).
  static void Function()? onAllowed;

  static const _keyPref = 'device_approval_key';
  static const _namePref = 'device_approval_name';

  /// Reads the phone's id and name once, at startup.
  static Future<void> load() async {
    try {
      final info = await _channel.invokeMapMethod<String, dynamic>('get');
      final id = info?['id']?.toString() ?? '';
      if (RegExp(r'^[A-Za-z0-9]{6,64}$').hasMatch(id)) hardwareKey = 'a-$id';
      // Header-safe: plain ASCII only.
      final name = (info?['name']?.toString() ?? '').replaceAll(RegExp(r'[^\x20-\x7E]'), '').trim();
      if (name.isNotEmpty) deviceName = name.length > 60 ? name.substring(0, 60) : name;
    } catch (_) {
      // Not Android, or the channel is missing: the older id is still sent.
    }
    // Kept for code that runs with the app closed (answering an invite from
    // its notification), where the phone's id cannot be asked for.
    try {
      final prefs = await SharedPreferences.getInstance();
      if (hardwareKey != null) await prefs.setString(_keyPref, hardwareKey!);
      if (deviceName != null) await prefs.setString(_namePref, deviceName!);
    } catch (_) {}
  }

  /// The same headers for a request made with the app closed.
  static Map<String, String> storedHeaders(SharedPreferences prefs, {String? deviceId}) {
    final key = hardwareKey ?? prefs.getString(_keyPref);
    final name = deviceName ?? prefs.getString(_namePref);
    return {
      if (key != null) 'X-Device-Key': key,
      if (name != null) 'X-Device-Name': name,
      if (deviceId != null && deviceId.isNotEmpty) 'X-Device-Id': deviceId,
    };
  }

  static Map<String, String> get headers => {
    if (hardwareKey != null) 'X-Device-Key': hardwareKey!,
    if (deviceName != null) 'X-Device-Name': deviceName!,
  };

  /// Sent with the room connection's handshake.
  static Map<String, dynamic> get socketAuth => {
    if (hardwareKey != null) 'deviceKey': hardwareKey,
    if (DeviceIdHolder.current != null) 'deviceId': DeviceIdHolder.current,
    if (deviceName != null) 'deviceName': deviceName,
  };

  /// A server answer: `device_pending` / `device_blocked` raise the gate.
  /// Returns whether [message] was one of them.
  static bool report(String? message, Object? code) {
    if (message != 'device_pending' && message != 'device_blocked') return false;
    final text = code?.toString();
    gate.value = DeviceGateInfo(
      blocked: message == 'device_blocked',
      code: (text == null || text.isEmpty) ? gate.value?.code : text,
    );
    return true;
  }

  static void clear() {
    if (gate.value == null) return;
    gate.value = null;
    onAllowed?.call();
  }
}
