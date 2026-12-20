import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '/core/localization/translation_keys.dart';

/// Downloads page ↔ the Android side (`SocialEngine.kt`, `SocialDownloadService.kt`).
/// Android reads links, builds the qualities, runs the downloads in the
/// background and keeps the list of finished files; this is a view of it.

enum SocialKind { video, audio }

/// One choice in the qualities window, as Android built it. [raw] goes back
/// unchanged when the download starts.
class SocialQuality {
  const SocialQuality(this.raw);

  final Map<String, dynamic> raw;

  SocialKind get kind =>
      raw['kind'] == 'audio' ? SocialKind.audio : SocialKind.video;
  int get height => (raw['height'] as num?)?.toInt() ?? 0;
  int? get bytes {
    final b = (raw['bytes'] as num?)?.toInt();
    return b == null || b <= 0 ? null : b;
  }

  bool get mp3 => raw['mp3'] == true;
  String get ext => raw['ext']?.toString() ?? '';
  int get abr => (raw['abr'] as num?)?.toInt() ?? 0;
}

/// What a link holds: title, site, picture and the qualities (audio first,
/// then video).
class SocialInfo {
  const SocialInfo({
    required this.url,
    required this.title,
    required this.site,
    this.thumbnail,
    this.uploader,
    required this.qualities,
  });

  final String url;
  final String title;
  final String site;
  final String? thumbnail;
  final String? uploader;
  final List<SocialQuality> qualities;

  factory SocialInfo.fromJson(String url, Map<String, dynamic> j) {
    String? str(String k) {
      final v = j[k]?.toString().trim();
      return v == null || v.isEmpty ? null : v;
    }

    return SocialInfo(
      url: str('webpage_url') ?? url,
      title: str('title') ?? url,
      site: str('extractor_key') ?? '',
      thumbnail: str('thumbnail'),
      uploader: str('uploader'),
      qualities: [
        for (final q in (j['qualities'] as List? ?? const []))
          if (q is Map) SocialQuality(Map<String, dynamic>.from(q)),
      ],
    );
  }
}

/// A progress / end report for one download.
class SocialDlEvent {
  const SocialDlEvent({
    required this.id,
    this.progress,
    this.job,
    this.item,
    this.error,
    this.done = false,
    this.started = false,
    this.canceled = false,
  });

  final String id;

  /// 0–100.
  final double? progress;

  /// The job that started (from the share window or this page).
  final Map<String, dynamic>? job;

  /// The finished download.
  final Map<String, dynamic>? item;
  final String? error;
  final bool done;
  final bool started;
  final bool canceled;

  static Map<String, dynamic>? _json(Object? v) {
    if (v is! String || v.isEmpty) return null;
    try {
      return jsonDecode(v) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  factory SocialDlEvent.fromMap(Map m) => SocialDlEvent(
    id: m['id']?.toString() ?? '',
    progress: (m['progress'] as num?)?.toDouble(),
    job: _json(m['job']),
    item: _json(m['item']),
    error: m['error']?.toString(),
    done: m['done'] == true,
    started: m['started'] == true,
    canceled: m['canceled'] == true,
  );
}

/// The message to show for a yt-dlp error (a translation key).
String socialErrorKey(String? message) {
  final m = (message ?? '').toLowerCase();
  if (m.contains('unsupported url') || m.contains('is not a valid url')) {
    return TranslationKeys.socialDlUnsupported;
  }
  if (m.contains('drm')) return TranslationKeys.socialDlDrm;
  if ([
    'private',
    'login',
    'logged-in',
    'sign in',
    'cookies',
    'not accessible',
  ].any(m.contains)) {
    return TranslationKeys.socialDlPrivate;
  }
  if (['unavailable', 'removed', 'not available', '404'].any(m.contains)) {
    return TranslationKeys.socialDlUnavailable;
  }
  if (m.contains('no space') || m.contains('enospc')) {
    return TranslationKeys.socialDlNoSpace;
  }
  if ([
    'errno 7',
    'no address associated',
    'unable to download',
    'timed out',
    'network',
  ].any(m.contains)) {
    return TranslationKeys.socialDlNetwork;
  }
  return TranslationKeys.socialDlFailed;
}

/// The first http(s) link in a text ("Look at this! https://…").
String? linkIn(String text) {
  final m = RegExp(r'https?://\S+').firstMatch(text);
  return m?.group(0)?.replaceAll(RegExp(r'''[.,)"']+$'''), '');
}

class SocialDlChannel {
  static const _methods = MethodChannel('telecinema/social_dl');
  static const _progress = EventChannel('telecinema/social_dl/progress');

  /// yt-dlp runs on Android only.
  bool get supported => !kIsWeb && Platform.isAndroid;

  Stream<SocialDlEvent>? _events;

  Stream<SocialDlEvent> get events => _events ??= _progress
      .receiveBroadcastStream()
      .where((e) => e is Map)
      .map((e) => SocialDlEvent.fromMap(e as Map))
      .asBroadcastStream();

  /// Reads the link. Throws a [PlatformException] (its message is yt-dlp's).
  Future<SocialInfo> info(String url) async {
    final raw = await _methods.invokeMethod<String>('info', {'url': url});
    return SocialInfo.fromJson(
      url,
      jsonDecode(raw ?? '{}') as Map<String, dynamic>,
    );
  }

  /// Starts a download in the background service.
  Future<void> start(Map<String, dynamic> job) =>
      _methods.invokeMethod<void>('start', {'job': jsonEncode(job)});

  Future<void> cancel(String id) =>
      _methods.invokeMethod<void>('cancel', {'id': id});

  Future<void> delete(String id) =>
      _methods.invokeMethod<void>('delete', {'id': id});

  Future<List<Map<String, dynamic>>> _array(String method) async {
    if (!supported) return const [];
    try {
      final raw = await _methods.invokeMethod<String>(method);
      return [
        for (final e in (jsonDecode(raw ?? '[]') as List))
          if (e is Map) Map<String, dynamic>.from(e),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Finished downloads, newest first.
  Future<List<Map<String, dynamic>>> list() => _array('list');

  /// Downloads running now.
  Future<List<Map<String, dynamic>>> active() => _array('active');

  /// The share window downloads directly only for a signed-in user.
  Future<void> setSignedIn(bool value) async {
    if (!supported) return;
    try {
      await _methods.invokeMethod<void>('setSignedIn', {'value': value});
    } catch (_) {}
  }
}
