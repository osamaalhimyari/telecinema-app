import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/entities/sound_meme.dart';

/// The on-device copy of the soundboard's audio.
///
/// Clips are tiny (tens of KB), immutable, and content-addressed, so the store
/// is deliberately dumb: a flat directory keyed by the server's filename, with
/// "does this file exist" as the entire cache-validity check. Nothing to
/// reconcile, nothing to invalidate.
///
/// The user can wipe it whenever they like — [clear] — and the next press
/// re-downloads, which is exactly the behaviour asked for: clearing frees space
/// without losing access to anything.
class MemeFileStore {
  Directory? _dir;

  /// Files present right now, by filename. Kept in memory so the board can show
  /// cached/not-cached without hitting the filesystem on every rebuild.
  final Set<String> _present = {};

  Future<Directory> _directory() async {
    final existing = _dir;
    if (existing != null) return existing;
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/memes');
    if (!await dir.exists()) await dir.create(recursive: true);
    _dir = dir;
    return dir;
  }

  /// Loads the set of already-downloaded clips. Call once at startup.
  Future<void> init() async {
    try {
      final dir = await _directory();
      _present
        ..clear()
        ..addAll(
          await dir
              .list()
              .where((e) => e is File)
              .map((e) => e.uri.pathSegments.last)
              .toSet(),
        );
    } catch (e) {
      debugPrint('meme store init failed: $e');
    }
  }

  /// Whether [meme]'s audio is on disk.
  bool has(SoundMeme meme) => _present.contains(meme.filename);

  /// Number of clips cached, for the settings screen.
  int get cachedCount => _present.length;

  /// Absolute path [meme] would live at (whether or not it exists yet).
  Future<String> pathFor(SoundMeme meme) async =>
      '${(await _directory()).path}/${meme.filename}';

  /// Records that a download completed, so [has] reflects it without a stat.
  void markPresent(SoundMeme meme) => _present.add(meme.filename);

  /// Total bytes on disk. Walks the directory, so call it for the settings
  /// screen rather than per frame.
  Future<int> cachedBytes() async {
    try {
      var total = 0;
      await for (final entry in (await _directory()).list()) {
        if (entry is File) total += await entry.length();
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// Deletes every cached clip. The library itself is untouched — the board
  /// still lists everything, and pressing re-fetches on demand.
  Future<void> clear() async {
    try {
      final dir = await _directory();
      await for (final entry in dir.list()) {
        if (entry is File) await entry.delete().catchError((_) => entry);
      }
    } catch (e) {
      debugPrint('meme cache clear failed: $e');
    } finally {
      _present.clear();
    }
  }

  /// Removes clips whose filename is no longer in [keep] — the audio of memes an
  /// admin has deleted. Cheap housekeeping run after a library refresh.
  Future<void> pruneTo(Set<String> keep) async {
    final stale = _present.difference(keep);
    if (stale.isEmpty) return;
    try {
      final dir = await _directory();
      for (final filename in stale) {
        await File('${dir.path}/$filename').delete().catchError((e) => e as File);
        _present.remove(filename);
      }
    } catch (e) {
      debugPrint('meme prune failed: $e');
    }
  }
}
