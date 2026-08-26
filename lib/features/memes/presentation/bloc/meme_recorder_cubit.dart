import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '/core/localization/translation_keys.dart';
import 'meme_recorder_state.dart';

/// Captures a clip for the soundboard — either recorded from the mic or picked
/// from the device — and holds it until the sheet uploads it.
///
/// Mirrors [VoiceMessageCubit]'s hold-to-record flow, but with a soundboard's
/// much tighter limits: a meme is a stab, not a message.
class MemeRecorderCubit extends Cubit<MemeRecorderState> {
  MemeRecorderCubit() : super(const MemeRecorderState());

  final AudioRecorder _recorder = AudioRecorder();
  Timer? _ticker;
  String? _path;
  DateTime? _startedAt;

  /// Recording auto-stops here. Comfortably past the 1–2s these are meant to be,
  /// while staying under the server's own ceiling.
  static const maxMs = 4000;

  /// Below this a press reads as a mis-tap rather than a recording.
  static const _minMs = 300;

  /// The server rejects anything longer; the picker checks against it too so a
  /// bad file is caught before the upload rather than after.
  static const _serverMaxMs = 6000;

  Future<void> startRecording() async {
    if (state.isRecording) return;

    if (!await _recorder.hasPermission()) {
      emit(state.copyWith(permissionDenied: true, errorKey: TranslationKeys.memeMicDenied));
      return;
    }

    final dir = await getTemporaryDirectory();
    _path = '${dir.path}/meme_${DateTime.now().millisecondsSinceEpoch}.m4a';
    try {
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          numChannels: 1,
          sampleRate: 44100,
          // No echo cancel / noise suppression here, unlike voice messages: a
          // meme is often a deliberately silly noise and the cleanup filters
          // tend to eat exactly the part that makes it funny.
        ),
        path: _path!,
      );
    } catch (e) {
      debugPrint('meme record failed to start: $e');
      _path = null;
      emit(state.copyWith(phase: MemeRecordPhase.idle));
      return;
    }

    _startedAt = DateTime.now();
    HapticFeedback.selectionClick();
    emit(
      state.copyWith(
        phase: MemeRecordPhase.recording,
        elapsedMs: 0,
        permissionDenied: false,
        clearError: true,
        clearClip: true,
      ),
    );

    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 50), (_) {
      final startedAt = _startedAt;
      if (startedAt == null) return;
      final ms = DateTime.now().difference(startedAt).inMilliseconds;
      emit(state.copyWith(elapsedMs: ms));
      if (ms >= maxMs) unawaited(stopRecording());
    });
  }

  /// Stops recording and keeps the clip if it was long enough.
  Future<void> stopRecording() async {
    if (!state.isRecording) return;
    final elapsed = state.elapsedMs;
    final path = await _stopRecorder();

    if (path == null) {
      emit(const MemeRecorderState());
      return;
    }

    if (elapsed < _minMs) {
      await _delete(path);
      emit(const MemeRecorderState(errorKey: TranslationKeys.memeTooShort));
      return;
    }

    HapticFeedback.selectionClick();
    emit(
      state.copyWith(
        phase: MemeRecordPhase.ready,
        clipPath: path,
        clipDurationMs: elapsed.clamp(0, maxMs),
        clearError: true,
      ),
    );
  }

  /// Accepts a file the user picked. Its real duration is read back before it is
  /// accepted, so a 3-minute song is refused here rather than by the server.
  Future<void> useFile(String path) async {
    int? durationMs;
    final probe = AudioPlayer();
    try {
      final duration = await probe.setFilePath(path);
      durationMs = duration?.inMilliseconds;
    } catch (e) {
      debugPrint('meme file probe failed: $e');
    } finally {
      await probe.dispose();
    }

    if (durationMs == null || durationMs <= 0) {
      emit(state.copyWith(errorKey: TranslationKeys.memeUploadFailed));
      return;
    }
    if (durationMs > _serverMaxMs) {
      emit(state.copyWith(errorKey: TranslationKeys.memeTooLong));
      return;
    }

    emit(
      state.copyWith(
        phase: MemeRecordPhase.ready,
        clipPath: path,
        clipDurationMs: durationMs,
        clearError: true,
      ),
    );
  }

  /// Throws the captured clip away and returns to the idle prompt.
  Future<void> discard() async {
    final path = state.clipPath;
    if (path != null) await _delete(path);
    emit(const MemeRecorderState());
  }

  Future<String?> _stopRecorder() async {
    _ticker?.cancel();
    _ticker = null;
    _startedAt = null;
    String? path;
    try {
      path = await _recorder.stop();
    } catch (e) {
      debugPrint('meme record failed to stop: $e');
    }
    path ??= _path;
    _path = null;
    return path;
  }

  Future<void> _delete(String path) async {
    try {
      await File(path).delete();
    } catch (_) {
      /* already gone */
    }
  }

  @override
  Future<void> close() async {
    _ticker?.cancel();
    try {
      if (await _recorder.isRecording()) await _recorder.stop();
    } catch (_) {}
    await _recorder.dispose();
    return super.close();
  }
}
