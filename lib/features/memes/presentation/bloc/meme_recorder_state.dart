import 'package:equatable/equatable.dart';

enum MemeRecordPhase { idle, recording, ready }

/// Drives the "add a sound" sheet: hold-to-record, then name and upload.
class MemeRecorderState extends Equatable {
  const MemeRecorderState({
    this.phase = MemeRecordPhase.idle,
    this.elapsedMs = 0,
    this.clipPath,
    this.clipDurationMs = 0,
    this.permissionDenied = false,
    this.errorKey,
  });

  final MemeRecordPhase phase;

  /// Milliseconds recorded so far — drives the progress ring against the cap.
  final int elapsedMs;

  /// The captured (or picked) file, once there is one to upload.
  final String? clipPath;
  final int clipDurationMs;

  final bool permissionDenied;
  final String? errorKey;

  bool get isRecording => phase == MemeRecordPhase.recording;
  bool get hasClip => phase == MemeRecordPhase.ready && clipPath != null;

  MemeRecorderState copyWith({
    MemeRecordPhase? phase,
    int? elapsedMs,
    String? clipPath,
    int? clipDurationMs,
    bool? permissionDenied,
    String? errorKey,
    bool clearError = false,
    bool clearClip = false,
  }) => MemeRecorderState(
    phase: phase ?? this.phase,
    elapsedMs: elapsedMs ?? this.elapsedMs,
    clipPath: clearClip ? null : (clipPath ?? this.clipPath),
    clipDurationMs: clearClip ? 0 : (clipDurationMs ?? this.clipDurationMs),
    permissionDenied: permissionDenied ?? this.permissionDenied,
    errorKey: clearError ? null : (errorKey ?? this.errorKey),
  );

  @override
  List<Object?> get props => [
    phase,
    elapsedMs,
    clipPath,
    clipDurationMs,
    permissionDenied,
    errorKey,
  ];
}
