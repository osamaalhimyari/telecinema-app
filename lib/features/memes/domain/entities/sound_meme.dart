import 'package:equatable/equatable.dart';

/// One clip in the shared soundboard.
///
/// The library is global rather than per-room: a meme added during one room is
/// still there the next time anyone plays. Clients cache the audio on device and
/// may clear that cache freely — the server copy is what lets it come straight
/// back the moment someone presses it again.
class SoundMeme extends Equatable {
  const SoundMeme({
    required this.id,
    required this.name,
    required this.durationMs,
    required this.fileSize,
    required this.checksum,
    required this.filename,
    required this.downloadPath,
  });

  final int id;
  final String name;
  final int durationMs;
  final int fileSize;

  /// SHA-256 of the audio. The server dedupes on it, so two people uploading the
  /// same sound share one clip.
  final String checksum;

  /// Content-addressed name; reused verbatim on disk so the local file keeps the
  /// right extension for the decoder.
  final String filename;

  /// Server-relative path, joined onto the configured origin at download time so
  /// a user-overridden server still fetches locally.
  final String downloadPath;

  /// Rendered length, e.g. "1.4s".
  String get durationLabel => '${(durationMs / 1000).toStringAsFixed(1)}s';

  @override
  List<Object?> get props => [id, name, durationMs, fileSize, checksum, filename, downloadPath];
}

/// The whole library plus the server's content hash for it.
class MemeLibrary extends Equatable {
  const MemeLibrary({required this.revision, required this.memes});

  const MemeLibrary.empty() : revision = '', memes = const [];

  /// Replayed on the next fetch so an unchanged library costs a few bytes.
  final String revision;

  /// Newest clip first — the order the server sends.
  final List<SoundMeme> memes;

  bool get isEmpty => memes.isEmpty;

  @override
  List<Object?> get props => [revision, memes];
}
