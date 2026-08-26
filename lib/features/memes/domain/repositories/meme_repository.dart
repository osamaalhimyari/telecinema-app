import 'package:dartz/dartz.dart';

import '/core/errors/failures.dart';
import '../entities/sound_meme.dart';

/// Reads and writes the shared soundboard: its list, its uploads, and the local
/// copy of each clip's audio.
abstract class MemeRepository {
  /// The cached library, read synchronously so the board draws instantly.
  MemeLibrary? cached();

  /// Re-fetches from the server, replaying [knownRevision] so an unchanged
  /// library costs a near-empty response.
  ///
  /// `Right(null)` means "unchanged — keep what you have".
  Future<Either<Failure, MemeLibrary?>> refresh({String? knownRevision});

  /// Uploads a clip and returns the stored row (which may be an existing clip,
  /// if the server recognised the same audio).
  Future<Either<Failure, SoundMeme>> upload({
    required String filePath,
    required String name,
    required int durationMs,
    String? uploaderName,
  });

  /// The local path of [meme]'s audio, downloading it first if needed. Null when
  /// it isn't cached and can't be fetched right now.
  Future<String?> ensureLocal(SoundMeme meme);

  /// Whether [meme]'s audio is already on disk.
  bool isCached(SoundMeme meme);

  /// Bytes currently used by cached clips.
  Future<int> cachedBytes();

  /// Number of clips currently on disk.
  int get cachedCount;

  /// Deletes every cached clip; the library is untouched and pressing a clip
  /// re-downloads it.
  Future<void> clearCache();
}
