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

  /// A playlist's "for all" choice: the best audio, or the best video up to
  /// [height]; Android settles it for each video when it downloads.
  bool get auto => raw['mode'] == 'auto';

  /// A finished "for all" download: [height] / [ext] are what the video got.
  bool get exact => raw['exact'] == true;
  String get ext => raw['ext']?.toString() ?? '';
  int get abr => (raw['abr'] as num?)?.toInt() ?? 0;
}

/// One video of a playlist.
class SocialEntry {
  const SocialEntry({
    required this.url,
    required this.title,
    this.site = '',
    this.thumbnail,
    this.seconds = 0,
  });

  final String url;
  final String title;

  /// "Youtube"…, or '' until Android reads the video.
  final String site;
  final String? thumbnail;

  /// 0 = the site didn't say.
  final int seconds;

  /// "3:07", "1:02:45", or '' when unknown.
  String get duration {
    if (seconds <= 0) return '';
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
  }
}

/// What a link holds: title, site, picture and the qualities (audio first,
/// then video). A playlist holds its videos ([entries]) and its qualities
/// are the "for all" choices.
class SocialInfo {
  const SocialInfo({
    required this.url,
    required this.title,
    required this.site,
    this.thumbnail,
    this.uploader,
    required this.qualities,
    this.entries = const [],
  });

  final String url;
  final String title;
  final String site;
  final String? thumbnail;
  final String? uploader;
  final List<SocialQuality> qualities;
  final List<SocialEntry> entries;

  bool get isPlaylist => entries.isNotEmpty;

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
      entries: [
        if (j['playlist'] == true)
          for (final e in (j['entries'] as List? ?? const []))
            if (e is Map && (e['url']?.toString() ?? '').isNotEmpty)
              SocialEntry(
                url: e['url'].toString(),
                title: (e['title']?.toString().trim() ?? '').isEmpty
                    ? e['url'].toString()
                    : e['title'].toString().trim(),
                site: e['site']?.toString() ?? '',
                thumbnail: (e['thumbnail']?.toString() ?? '').isEmpty
                    ? null
                    : e['thumbnail'].toString(),
                seconds: (e['duration'] as num?)?.toInt() ?? 0,
              ),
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
    this.running = false,
    this.canceled = false,
    this.prepare,
    this.prepareDone = 0,
    this.prepareTotal = 0,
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

  /// Its turn came (two download at a time, the others wait).
  final bool running;
  final bool canceled;

  /// The downloader itself is being fetched (the first time on this phone):
  /// true with [prepareDone] of [prepareTotal] bytes, false when it ended,
  /// null for every other event.
  final bool? prepare;
  final int prepareDone;
  final int prepareTotal;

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
    running: m['running'] == true,
    prepare: m['prepare'] is bool ? m['prepare'] as bool : null,
    prepareDone: m['prepare'] == true ? (m['done'] as num?)?.toInt() ?? 0 : 0,
    prepareTotal: m['prepare'] == true ? (m['total'] as num?)?.toInt() ?? 0 : 0,
    canceled: m['canceled'] == true,
  );
}

/// Android refused the start: the downloads fill the limit the user set.
const socialLimitError = 'storage-limit';

/// The message to show for a yt-dlp error (a translation key).
String socialErrorKey(String? message) {
  final m = (message ?? '').toLowerCase();
  if (m.contains(socialLimitError)) return TranslationKeys.socialDlLimit;
  if (m == 'file-gone') return TranslationKeys.socialDlFileGone;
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

  /// Queues downloads in the background service (two run at a time).
  /// Throws a [PlatformException] with code `limit` when the storage limit
  /// is reached (nothing is deleted to make room).
  Future<void> start(List<Map<String, dynamic>> jobs) =>
      _methods.invokeMethod<void>('start', {'jobs': jsonEncode(jobs)});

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

  /// Finished and failed downloads, newest first (`status`: done / failed).
  Future<List<Map<String, dynamic>>> list() => _array('list');

  /// Downloads waiting or running now.
  Future<List<Map<String, dynamic>>> active() => _array('active');

  /// Bytes the downloads take now, and the "keep at most" limit (0 = none).
  Future<({int used, int limit})> storage() async {
    if (!supported) return (used: 0, limit: 0);
    try {
      final raw = await _methods.invokeMethod<String>('storage');
      final j = jsonDecode(raw ?? '{}') as Map<String, dynamic>;
      return (
        used: (j['used'] as num?)?.toInt() ?? 0,
        limit: (j['limit'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return (used: 0, limit: 0);
    }
  }

  /// 0 = no limit.
  Future<void> setLimit(int bytes) =>
      _methods.invokeMethod<void>('setLimit', {'bytes': bytes});

  /// The share window downloads directly only for a signed-in user.
  Future<void> setSignedIn(bool value) async {
    if (!supported) return;
    try {
      await _methods.invokeMethod<void>('setSignedIn', {'value': value});
    } catch (_) {}
  }
}
