import 'dart:async';
import 'dart:io' show Platform;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '/core/auth/auth_session.dart';
import '/core/network/api_client.dart';
import '/logic/storage/key_value_storage.dart';
import 'config_refresh.dart';
import 'invite_notification.dart';

/// Push notifications (Firebase Cloud Messaging): a room created in one of the
/// user's groups, and invites to watch.
///
/// While notifications are on and an account is signed in, this device's
/// Firebase token is registered with the server (`POST /push/register`).
/// Turning them off in Settings, or signing out, removes it — the server only
/// sends to registered devices. Android / iOS only; a no-op elsewhere.
///
/// The system shows a notification itself while the app is in the background.
/// In the foreground Firebase shows nothing, so [messengerKey] shows it as an
/// in-app banner. Pressing either opens the room through [openRoom]. An invite
/// on Android is drawn by [InviteNotification] instead, to be answered there.
class PushService extends ChangeNotifier {
  PushService(this._api, this._storage);

  static const _enabledKey = 'push_enabled';

  final ApiClient _api;
  final KeyValueStorage _storage;

  /// Given to `MaterialApp` so a foreground notification can be shown.
  final messengerKey = GlobalKey<ScaffoldMessengerState>();

  /// Opens a room by slug; set by the router.
  void Function(String slug)? openRoom;

  /// Opens a title page (release alerts: new episode / movie release).
  void Function(String type, String id)? openTitle;

  /// A release alert arrived while the app is open (refresh the bell).
  void Function()? onRelease;

  /// A "refresh your settings" push arrived while the app is open.
  void Function()? onConfigRefresh;

  /// App language for the notification text; set at startup.
  String Function() language = () => 'en';

  /// Label of the banner's action button; set at startup.
  String Function() openLabel = () => 'Open';

  bool _started = false;
  bool _signedIn = false;
  String? _registered;
  StreamSubscription<String>? _refreshSub;

  bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// The user's choice in Settings (on by default).
  bool get enabled => _storage.getBool(_enabledKey) ?? true;

  /// Attaches the message listeners. Call once, after `Firebase.initializeApp`.
  void start() {
    if (!supported || _started) return;
    _started = true;
    _subscribeAll();
    FirebaseMessaging.onMessage.listen(_showForeground);
    FirebaseMessaging.onMessageOpenedApp.listen(_open);
    if (Platform.isAndroid) {
      InviteNotification.start((slug) {
        WidgetsBinding.instance.addPostFrameCallback((_) => openRoom?.call(slug));
        WidgetsBinding.instance.scheduleFrame();
      }).catchError((Object e) => debugPrint('Invite notifications failed: $e'));
    }
    // Opened from a notification while the app was closed.
    FirebaseMessaging.instance.getInitialMessage().then((m) {
      if (m == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(m));
    }).catchError((_) {});
    _refreshSub = FirebaseMessaging.instance.onTokenRefresh.listen((token) {
      if (_signedIn && enabled) _send(token);
    });
  }

  /// An account signed in (also on every app start with a stored session).
  Future<void> onSignedIn() async {
    _signedIn = true;
    if (enabled) await _register();
  }

  /// Call while the session token is still valid: the device stops receiving
  /// this account's notifications.
  Future<void> beforeSignOut() async {
    _signedIn = false;
    await _unregister();
  }

  /// The Settings switch. Returns false when turning on failed (permission
  /// refused, or no connection).
  Future<bool> setEnabled(bool value) async {
    if (!supported) return false;
    if (!value) {
      await _storage.setBool(_enabledKey, false);
      notifyListeners();
      await _unregister();
      return true;
    }
    final ok = !_signedIn || await _register();
    if (ok) {
      await _storage.setBool(_enabledKey, true);
      notifyListeners();
    }
    return ok;
  }

  Future<bool> _register() async {
    if (!supported) return false;
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        return false;
      }
      final token = await messaging.getToken();
      if (token == null || token.isEmpty) return false;
      return await _send(token);
    } catch (e) {
      debugPrint('Push register failed: $e');
      return false;
    }
  }

  Future<bool> _send(String token) async {
    try {
      final res = await _api.post(
        '/push/register',
        data: {
          'token': token,
          'platform': Platform.isIOS ? 'ios' : 'android',
          'lang': language(),
          'actions': Platform.isAndroid,
        },
      );
      if (res.success) _registered = token;
      return res.success;
    } catch (e) {
      debugPrint('Push register failed: $e');
      return false;
    }
  }

  Future<void> _unregister() async {
    if (!supported) return;
    final token = _registered;
    _registered = null;
    try {
      // Only with a live session: a 401 here would start a re-auth.
      if (token != null && (AuthSession.token ?? '').isNotEmpty) {
        await _api
            .post('/push/unregister', data: {'token': token})
            .timeout(const Duration(seconds: 6));
      }
    } catch (_) {}
    try {
      // Invalidates the token, so the server drops it even if the call above
      // did not get through.
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
    // The topic went with the token.
    _subscribeAll();
  }

  /// Every install listens on one topic, signed in or not, so the owner can
  /// reach all of them from the Firebase console.
  void _subscribeAll() {
    try {
      FirebaseMessaging.instance
          .subscribeToTopic(ConfigRefreshPush.topic)
          .catchError((Object e) => debugPrint('Topic subscribe failed: $e'));
    } catch (e) {
      debugPrint('Topic subscribe failed: $e');
    }
  }

  String? _slug(RemoteMessage m) {
    final slug = m.data['slug'];
    return slug is String && slug.isNotEmpty ? slug : null;
  }

  void _open(RemoteMessage m) {
    final release = _release(m);
    if (release != null) return openTitle?.call(release.type, release.id);
    final slug = _slug(m);
    if (slug != null) openRoom?.call(slug);
  }

  /// A release alert (new episode / movie release): opens the title page.
  ({String type, String id})? _release(RemoteMessage m) {
    if (m.data['type'] != 'release') return null;
    final id = m.data['mediaId'];
    final type = m.data['mediaType'];
    if (id is! String || id.isEmpty) return null;
    return (type: type == 'series' ? 'series' : 'movie', id: id);
  }

  void _showForeground(RemoteMessage m) {
    if (ConfigRefreshPush.matches(m.data)) onConfigRefresh?.call();
    if (InviteNotification.isInvite(m)) {
      InviteNotification.show(m.data);
      return;
    }
    if (_release(m) != null) onRelease?.call();
    final n = m.notification;
    final messenger = messengerKey.currentState;
    if (n == null || messenger == null) return;
    final slug = _slug(m);
    final title = n.title ?? '';
    final body = n.body ?? '';
    final rawImage = n.android?.imageUrl ?? n.apple?.imageUrl ?? m.data['image']?.toString();
    final image = rawImage != null && rawImage.startsWith('https://') ? rawImage : null;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 8),
          content: Row(
            children: [
              if (image != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: CachedNetworkImage(
                    imageUrl: image,
                    width: 96,
                    height: 54,
                    fit: BoxFit.cover,
                    errorWidget: (_, _, _) => const SizedBox(width: 96, height: 54),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title.isNotEmpty)
                      Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (body.isNotEmpty) Text(body),
                  ],
                ),
              ),
            ],
          ),
          action: _release(m) != null
              ? SnackBarAction(label: openLabel(), onPressed: () => _open(m))
              : slug == null
                  ? null
                  : SnackBarAction(
                      label: openLabel(),
                      onPressed: () => openRoom?.call(slug),
                    ),
        ),
      );
  }

  @override
  void dispose() {
    _refreshSub?.cancel();
    super.dispose();
  }
}
