import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// Plays soundboard clips with **retrigger** semantics.
///
/// Each clip owns its own player, and pressing a clip that is already sounding
/// restarts it from zero rather than layering a second copy. That is what turns
/// rapid taps into a stutter — "fh fh fh" — while a single press rings out in
/// full as "FAHHHH". Different clips keep their own players, so two people
/// pressing different memes still overlap naturally.
///
/// Separate from [VoicePlaybackCubit], which is one-at-a-time by design for chat
/// voice messages; a soundboard wants the opposite.
class MemePlayer {
  MemePlayer();

  final Map<int, AudioPlayer> _players = {};

  /// Most-recently-pressed clip ids, oldest first. Bounds how many native
  /// decoders stay alive on a device that has cycled through a big board.
  final List<int> _recent = [];

  /// Players kept warm. Beyond this the least-recently-pressed is disposed; it
  /// is re-created (and re-buffered) on its next press.
  static const _maxPlayers = 8;

  /// Fires [memeId] from the audio at [filePath], restarting it if it is already
  /// playing. Never throws and never blocks the caller for the clip's duration —
  /// a press must feel instant even mid-stutter.
  Future<void> play(int memeId, String filePath) async {
    var player = _players[memeId];

    if (player == null) {
      await _evictIfFull();
      player = AudioPlayer();
      _players[memeId] = player;
      try {
        await player.setFilePath(filePath);
      } catch (e) {
        debugPrint('meme $memeId failed to load: $e');
        _players.remove(memeId);
        await player.dispose();
        return;
      }
    }

    _touch(memeId);

    try {
      // Rewind first so a press mid-playback restarts rather than being ignored
      // (just_audio treats play() on an already-playing source as a no-op).
      await player.seek(Duration.zero);
      // NOT awaited: play()'s future completes when the clip *finishes*, so
      // awaiting it would stall the next press by the length of the sound.
      unawaited(player.play().catchError((_) {}));
    } catch (e) {
      debugPrint('meme $memeId failed to play: $e');
    }
  }

  /// Silences everything immediately — used when a room closes so a clip can't
  /// keep sounding after the user has left.
  Future<void> stopAll() async {
    for (final player in _players.values) {
      try {
        await player.stop();
      } catch (_) {
        /* already torn down */
      }
    }
  }

  /// Drops a clip's player, e.g. after its cached file was deleted so the next
  /// press reloads from a freshly downloaded copy.
  Future<void> forget(int memeId) async {
    final player = _players.remove(memeId);
    _recent.remove(memeId);
    if (player != null) await player.dispose().catchError((_) {});
  }

  /// Drops every player. Called when the cache is cleared.
  Future<void> forgetAll() async {
    final players = _players.values.toList();
    _players.clear();
    _recent.clear();
    for (final player in players) {
      await player.dispose().catchError((_) {});
    }
  }

  void _touch(int memeId) {
    _recent
      ..remove(memeId)
      ..add(memeId);
  }

  Future<void> _evictIfFull() async {
    while (_players.length >= _maxPlayers && _recent.isNotEmpty) {
      await forget(_recent.first);
    }
  }

  Future<void> dispose() => forgetAll();
}
