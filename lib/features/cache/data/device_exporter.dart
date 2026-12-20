import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/entities/cached_video.dart';

/// Copies a finished cached video out of the app's private storage into a
/// place the user can reach with any other app ("Save to device").
///
///   * Android — `Download/TeleCinema/` through MediaStore (stream-copied by
///     the native side, so a multi-GB file never sits in memory).
///   * Windows / macOS / Linux — the user's Downloads folder.
///   * iOS — the system share sheet ("Save to Files").
class DeviceExporter {
  static const _channel = MethodChannel('telecinema/device_export');

  /// Returns where the copy landed (for the confirmation message), an empty
  /// string when the system share sheet took over, or null when the cached
  /// file is missing, storage access was refused, or the copy failed.
  /// [shareOrigin] anchors the share sheet (iPad shows it as a popover).
  Future<String?> save(CachedVideo video, {Rect? shareOrigin}) async {
    final path = video.localPath;
    if (kIsWeb || !video.isDone || path == null) return null;
    final src = File(path);
    if (!await src.exists()) return null;
    return saveFile(path, await _fileName(video, src), shareOrigin: shareOrigin);
  }

  /// Copies any file of the app ([path]) out as [name] (a Downloads page
  /// video or audio); same answers as [save].
  Future<String?> saveFile(String path, String name, {Rect? shareOrigin}) async {
    if (kIsWeb) return null;
    final src = File(path);
    if (!await src.exists()) return null;

    try {
      if (Platform.isAndroid) {
        final saved = await _channel.invokeMethod<String>('saveToDownloads', {
          'path': path,
          'name': name,
        });
        if (saved != null) return saved;
        // Android 9 and older write straight to shared storage, which needs
        // the storage grant: ask once, then retry.
        if (!await Permission.storage.request().isGranted) return null;
        return await _channel.invokeMethod<String>('saveToDownloads', {
          'path': path,
          'name': name,
        });
      }
      if (Platform.isIOS) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(path, name: name)],
            sharePositionOrigin: shareOrigin,
          ),
        );
        return '';
      }
      final dir = await getDownloadsDirectory();
      if (dir == null) return null;
      final target = await _freeTarget(dir.path, name);
      await src.copy(target.path);
      return target.path;
    } catch (_) {
      return null;
    }
  }

  /// `<room title>.<ext>` with characters a file name can't hold removed.
  Future<String> _fileName(CachedVideo video, File src) async {
    var base = (video.title.isEmpty ? video.slug : video.title)
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (base.length > 120) base = base.substring(0, 120).trim();
    if (base.isEmpty) base = video.slug;
    return '$base.${await _extension(src)}';
  }

  /// The cached file's extension — except that a torrent stream URL carries
  /// none, so its cache file is named `.mp4` even when it is Matroska/WebM.
  Future<String> _extension(File src) async {
    final seg = src.path.split(RegExp(r'[\\/]')).last;
    final dot = seg.lastIndexOf('.');
    final ext = dot > 0 ? seg.substring(dot + 1).toLowerCase() : 'mp4';
    if (ext != 'mp4') return ext;
    try {
      final head = await src.openRead(0, 64).expand((c) => c).toList();
      final ebml =
          head.length >= 4 &&
          head[0] == 0x1a &&
          head[1] == 0x45 &&
          head[2] == 0xdf &&
          head[3] == 0xa3;
      if (ebml) {
        return String.fromCharCodes(head).contains('webm') ? 'webm' : 'mkv';
      }
    } catch (_) {
      /* keep the cached extension */
    }
    return ext;
  }

  /// `name`, or `name (2)`, `name (3)`… when that file already exists.
  Future<File> _freeTarget(String dir, String name) async {
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    final sep = Platform.pathSeparator;
    var target = File('$dir$sep$name');
    for (var i = 2; await target.exists(); i++) {
      target = File('$dir$sep$base ($i)$ext');
    }
    return target;
  }
}
