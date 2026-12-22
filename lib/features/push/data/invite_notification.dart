import 'dart:convert';
import 'dart:ui' show DartPluginRegistrant;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '/core/config/server_address.dart';
import '/core/device/device_approval.dart';
import '/features/auth/data/datasources/auth_token_store.dart';
import '/logic/storage/shared_prefs_storage.dart';
import 'config_refresh.dart';

/// "Invite to watch" on Android, drawn by the app so it can be answered from
/// the notification: Coming, Can't come, or a note (`POST /rooms/:slug/rsvp`).
/// Pressing the notification itself opens the room.
///
/// The server sends it as a data message with every text already in the
/// device's language. Showing it and answering it usually happen while the app
/// is closed, in a background isolate without the app's injected services.
class InviteNotification {
  InviteNotification._();

  static const _id = 1;
  static const _noteAction = 'note';
  static final _plugin = FlutterLocalNotificationsPlugin();

  static bool isInvite(RemoteMessage m) =>
      m.notification == null && m.data['type'] == 'invite' && '${m.data['slug'] ?? ''}'.isNotEmpty;

  /// Registers the handlers; [openRoom] runs when an invite is pressed, also
  /// when that started the app.
  static Future<void> start(void Function(String slug) openRoom) async {
    FirebaseMessaging.onBackgroundMessage(_onBackgroundMessage);
    void open(NotificationResponse? r) {
      final slug = _decode(r?.payload)?['slug'];
      if (slug != null) openRoom(slug);
    }

    await _init(onPressed: open);
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) open(launch?.notificationResponse);
  }

  static Future<void> _init({void Function(NotificationResponse)? onPressed}) => _plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ),
    onDidReceiveNotificationResponse: onPressed,
    onDidReceiveBackgroundNotificationResponse: _onAction,
  );

  static Future<void> show(Map<String, dynamic> data) async {
    final invite = data.map((k, v) => MapEntry(k, '$v'));
    await _draw(invite, body: invite['body'] ?? '', actions: _answers(invite), picture: await _picture(invite['image']));
  }

  static List<AndroidNotificationAction> _answers(Map<String, String> invite) => [
    for (final answer in const ['coming', 'declined'])
      AndroidNotificationAction(answer, invite[answer] ?? answer, cancelNotification: false),
    _note(invite),
  ];

  static AndroidNotificationAction _note(Map<String, String> invite) => AndroidNotificationAction(
    _noteAction,
    invite['note'] ?? '',
    cancelNotification: false,
    inputs: [AndroidNotificationActionInput(label: invite['noteHint'])],
  );

  static Future<void> _draw(
    Map<String, String> invite, {
    required String body,
    required List<AndroidNotificationAction> actions,
    ByteArrayAndroidBitmap? picture,
  }) => _plugin.show(
    id: _id,
    title: invite['title'],
    body: body,
    payload: jsonEncode(invite),
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        // The channel made in MainActivity; created here too when the app was
        // never opened since the install.
        'rooms',
        'Rooms and invites',
        importance: Importance.high,
        priority: Priority.high,
        // One notification per room: the answer replaces the invite.
        tag: invite['slug'],
        onlyAlertOnce: true,
        largeIcon: picture,
        styleInformation: picture == null
            ? BigTextStyleInformation(body)
            : BigPictureStyleInformation(picture, hideExpandedLargeIcon: true),
        actions: actions,
      ),
    ),
  );

  /// Sends the pressed answer (or the typed note) and shows the result in
  /// place of the invite.
  static Future<void> _answer(NotificationResponse r) async {
    final invite = _decode(r.payload);
    if (invite == null) return;
    final note = r.actionId == _noteAction ? (r.input ?? '').trim() : null;
    if (note != null && note.isEmpty) return _draw(invite, body: invite['body'] ?? '', actions: _answers(invite));
    final sent = await _send(invite['slug']!, note == null ? {'answer': r.actionId} : {'note': note});
    if (!sent) return _draw(invite, body: invite['failed'] ?? '', actions: _answers(invite));
    // Kept with the notification, so a later note shows next to the answer.
    final answered = note == null ? r.actionId : invite['answered'];
    final text = [if (answered != null) invite[answered] ?? answered, ?note].join(' · ');
    await _draw(
      {...invite, 'answered': ?answered},
      body: (invite['saved'] ?? '{answer}').replaceAll('{answer}', text),
      // A note may come before the answer: the answer buttons stay then.
      actions: answered == null ? _answers(invite).take(2).toList() : [if (note == null) _note(invite)],
    );
  }

  static Future<bool> _send(String slug, Map<String, dynamic> body) async {
    try {
      final token = await AuthTokenStore().readToken();
      if (token == null || token.isEmpty) return false;
      final prefs = await SharedPreferences.getInstance();
      // The same address the open app uses (it may have changed since).
      await prefs.reload();
      final server = ServerAddress.fromStorage(SharedPrefsStorage(prefs), debugMode: kDebugMode);
      final res = await http
          .post(
            Uri.parse('$server/api/rooms/${Uri.encodeComponent(slug)}/rsvp'),
            headers: {
              'Authorization': 'Bearer $token',
              // Device approval: the same ids the open app sends.
              ...DeviceApproval.storedHeaders(prefs, deviceId: prefs.getString(StorageKeys.deviceId)),
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));
      return res.statusCode == 200;
    } catch (e) {
      debugPrint('Invite answer failed: $e');
      return false;
    }
  }

  static Future<ByteArrayAndroidBitmap?> _picture(String? url) async {
    if (url == null || !url.startsWith('http')) return null;
    try {
      final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 6));
      return res.statusCode == 200 && res.bodyBytes.isNotEmpty ? ByteArrayAndroidBitmap(res.bodyBytes) : null;
    } catch (_) {
      return null;
    }
  }

  static Map<String, String>? _decode(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final map = Map<String, String>.from(jsonDecode(payload) as Map);
      return (map['slug'] ?? '').isEmpty ? null : map;
    } catch (_) {
      return null;
    }
  }
}

/// An invite, or a "refresh your settings" push, arrived while the app is in
/// the background or closed.
@pragma('vm:entry-point')
Future<void> _onBackgroundMessage(RemoteMessage m) async {
  if (ConfigRefreshPush.matches(m.data)) return ConfigRefreshPush.refreshInBackground();
  if (!InviteNotification.isInvite(m)) return;
  await InviteNotification._init();
  await InviteNotification.show(m.data);
}

/// A button of the invite was pressed.
@pragma('vm:entry-point')
Future<void> _onAction(NotificationResponse r) async {
  DartPluginRegistrant.ensureInitialized();
  await InviteNotification._init();
  await InviteNotification._answer(r);
}
