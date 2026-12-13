import 'room.dart';
import 'room_type.dart';

/// Inputs for creating a room. Exactly one source field is required, matching
/// the chosen [type]:
///   * [RoomType.external] → [externalUrl]
///   * [RoomType.download] → [videoUrl]
///   * [RoomType.torrent]  → [magnet]
///   * [RoomType.upload]   → [localVideoPath]
///   * [RoomType.local]    → [localVideoPath] (kept on-device; the file is only
///                           sent to the server when [uploadToServer] is set)
class CreateRoomParams {
  const CreateRoomParams({
    required this.name,
    required this.type,
    required this.groupId,
    this.password,
    this.externalUrl,
    this.videoUrl,
    this.audioUrl,
    this.magnet,
    this.localVideoPath,
    this.uploadToServer = false,
    this.reactions,
    this.category,
    this.imdbId,
    this.maxHeight,
    this.thumbnail,
    this.streamSource,
    this.streamRef,
    this.videoMode,
    this.targetSlug,
  });

  /// Empty rooms: `stream` (kept for good) or `download`.
  final String? videoMode;

  /// Set when the video is added to an existing (empty) room instead of
  /// creating one: the same form posts to `/rooms/:slug/source`.
  final String? targetSlug;

  /// `stream` from a source script: its key and the ref the server runs again
  /// for the link (and later for a fresh one). Null for a pasted stream link.
  final String? streamSource;
  final String? streamRef;

  final String name;
  final RoomType type;

  /// The group the room is created in — required; only its members see it.
  final int groupId;
  final String? password;
  final String? externalUrl;
  final String? videoUrl;

  /// Companion audio stream for a YouTube `download` room: when set, [videoUrl]
  /// is a video-only googlevideo URL (resolved on-device) and the server muxes
  /// the two with ffmpeg. Null for every other source (the single [videoUrl]
  /// already carries audio).
  final String? audioUrl;

  final String? magnet;
  final String? localVideoPath;

  /// For a `local` room, whether to ALSO upload the file to the server so
  /// viewers without their own copy can stream it online. When true the create
  /// call goes out as multipart (like an upload room) but stays `roomType:local`.
  final bool uploadToServer;

  final List<String>? reactions;
  final String? category;

  /// Poster image URL of the movie/series this room plays, carried from the
  /// catalogue. Stored as the room's thumbnail; when null the server assigns a
  /// random built-in placeholder instead.
  final String? thumbnail;

  /// IMDB id of the source title (e.g. `tt1190634`) when the room is created
  /// from the Browse catalogue; null otherwise. Persisted so the room can later
  /// search OpenSubtitles by IMDB id.
  final String? imdbId;

  /// Max video height for a server-side YouTube download (e.g. 1080), set only
  /// by the YouTube flow. Ignored by the server for non-YouTube sources.
  final int? maxHeight;
}

/// The outcome of a create call: either the room is ready immediately
/// ([room]), or a background download started and the client must poll
/// ([jobId]).
class CreateRoomResult {
  const CreateRoomResult({this.room, this.jobId});

  final Room? room;
  final String? jobId;

  bool get isPending => jobId != null;
}
