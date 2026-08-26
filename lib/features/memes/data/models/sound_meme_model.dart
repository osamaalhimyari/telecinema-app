import '../../domain/entities/sound_meme.dart';

/// JSON codec for the soundboard library.
///
/// The same shape travels both ways — it is what `GET /api/memes` returns and
/// what is written to the on-device index — so a cached library is re-read by
/// exactly the code that parsed it over the wire.
class SoundMemeModel {
  const SoundMemeModel._();

  /// Parses one clip, or null when the row is unusable (missing id/filename).
  /// Forgiving on purpose: one bad row should cost that clip, not the board.
  static SoundMeme? memeFromJson(Map<String, dynamic> json) {
    final id = (json['id'] as num?)?.toInt();
    final filename = (json['filename'] as String?)?.trim();
    if (id == null || id <= 0 || filename == null || filename.isEmpty) return null;

    final path = (json['downloadPath'] as String?)?.trim();
    return SoundMeme(
      id: id,
      name: (json['name'] as String?)?.trim().isNotEmpty == true
          ? (json['name'] as String).trim()
          : 'Meme',
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      fileSize: (json['fileSize'] as num?)?.toInt() ?? 0,
      checksum: (json['checksum'] as String?)?.trim() ?? '',
      filename: filename,
      // Fall back to the canonical route if an older server omits the path.
      downloadPath: path != null && path.isNotEmpty ? path : '/api/memes/$id/download',
    );
  }

  static Map<String, dynamic> memeToJson(SoundMeme m) => {
    'id': m.id,
    'name': m.name,
    'durationMs': m.durationMs,
    'fileSize': m.fileSize,
    'checksum': m.checksum,
    'filename': m.filename,
    'downloadPath': m.downloadPath,
  };

  /// Reads the `data` object of the API envelope (or a cached copy of it).
  static MemeLibrary libraryFromJson(Map<String, dynamic> json) {
    final memes = <SoundMeme>[];
    for (final raw in (json['memes'] as List<dynamic>? ?? const [])) {
      if (raw is! Map) continue;
      final meme = memeFromJson(Map<String, dynamic>.from(raw));
      if (meme != null) memes.add(meme);
    }
    return MemeLibrary(revision: (json['revision'] as String?) ?? '', memes: memes);
  }

  static Map<String, dynamic> libraryToJson(MemeLibrary library) => {
    'revision': library.revision,
    'memes': [for (final m in library.memes) memeToJson(m)],
  };
}
