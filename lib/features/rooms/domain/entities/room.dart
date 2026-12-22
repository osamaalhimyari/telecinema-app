import 'package:equatable/equatable.dart';

import '/core/config/app_config.dart';
import '/core/livetv/live_stream.dart';
import 'room_type.dart';

/// A single watch-party room. Streamable URLs are derived on the fly from the
/// stored filenames + [AppConfig.baseUrl], so the entity stays decoupled from
/// the deployment host.
class Room extends Equatable {
  const Room({
    required this.id,
    required this.name,
    required this.slug,
    required this.roomType,
    required this.hasPassword,
    required this.isUserCreated,
    required this.viewCount,
    required this.viewerCount,
    required this.reactions,
    this.externalUrl,
    this.videoFilename,
    this.thumbnailFilename,
    this.subtitleFilename,
    this.viewCountLabel,
    this.createdAgo,
    this.category,
    this.magnet,
    this.imdbId,
    this.episodeTitle,
    this.groupId,
    this.createdBy,
    this.hostOnly = false,
    this.startsAt,
    this.lastPosition,
    this.currentEpisodeId,
    this.videoSize,
    this.streamUrl,
    this.streamKind,
    this.streamSource,
    this.videoMode,
  });

  final int id;
  final String name;
  final String slug;
  final RoomType roomType;
  final bool hasPassword;
  final bool isUserCreated;
  final int viewCount;

  /// Live count of people currently inside the room (from the socket layer).
  final int viewerCount;

  /// The emoji palette this room offers for reactions.
  final List<String> reactions;

  final String? externalUrl;
  final String? videoFilename;
  final String? thumbnailFilename;
  final String? subtitleFilename;
  final String? viewCountLabel;
  final String? createdAgo;
  final String? category;

  /// Magnet URI for torrent rooms (exposed by the server only for this type).
  /// Used to stream the torrent on-device; null for every other room type.
  final String? magnet;

  /// IMDB id of the title this room plays (e.g. `tt1190634`), set when the room
  /// was created from the Browse catalogue. Drives the in-room "Download
  /// subtitle" search; null for manually created rooms (title search fallback).
  final String? imdbId;

  /// Title of this room's first video when it is an episode (`S1E1 (Pilot)`);
  /// the room's [name] is then the show alone. Null for movies and older rooms.
  final String? episodeTitle;

  /// The group this room belongs to (only its members can see it).
  final int? groupId;

  /// User id of the creator; null for legacy rooms made before accounts.
  final int? createdBy;

  /// Only the creator and the group owner may play / pause / seek.
  final bool hostOnly;

  /// Scheduled watch time (local time), or null.
  final DateTime? startsAt;

  /// Where the group stopped last time (seconds), or null.
  final double? lastPosition;

  /// The episode now playing in a series room; null for a plain room.
  final int? currentEpisodeId;

  /// Size in bytes of the room's (current episode's) server file, or null.
  final int? videoSize;

  /// `stream` rooms: what the player opens — the site's link itself, or the
  /// server relay path `/ext/<slug>` (made absolute in [videoUrl]).
  final String? streamUrl;

  /// `stream` rooms: `mp4` or `hls`.
  final String? streamKind;

  /// `stream` rooms: the source script key (null for a pasted link). Only such
  /// rooms can ask the server for a fresh link when theirs expires.
  final String? streamSource;

  /// Empty rooms: `stream` or `download`, chosen at creation. `stream` stays
  /// for the room's whole life: every video added later is streamed.
  final String? videoMode;

  bool get isStreamOnly => videoMode == 'stream';

  bool get isSeries => currentEpisodeId != null;

  bool get isExternal => roomType.isExternal;

  bool get isTv => roomType.isTv;

  /// For a live-TV room, the unpacked source (stream URL + per-channel headers +
  /// channel path for token refresh); null for every other room type. The
  /// packed string is stored in [externalUrl].
  LiveStreamRef? get liveStream =>
      roomType.isTv ? LiveStreamCodec.unpack(externalUrl) : null;

  /// Streamable video URL: the swarm stream for torrent rooms, the server proxy
  /// for youtube/live-TV rooms, the stored file for upload/download rooms, null
  /// for external (WebView) rooms.
  String? get videoUrl {
    if (isExternal) return null;
    if (roomType.isEmpty) return null;
    if (roomType.isStream) {
      final s = streamUrl ?? '';
      if (s.isEmpty) return null;
      return s.startsWith('/') ? '${AppConfig.baseUrl}$s' : s;
    }
    if (isTv) return AppConfig.liveStreamUrl(slug);
    if (roomType.isTorrent) return AppConfig.torrentStreamUrl(slug);
    if (roomType.isYoutube) return AppConfig.youtubeStreamUrl(slug);
    // A `local` room only has a server URL when the creator also uploaded the
    // file (as an online fallback for viewers without their own copy).
    if (roomType.isLocal) {
      return (videoFilename?.isNotEmpty ?? false)
          ? AppConfig.videoUrl(videoFilename)
          : null;
    }
    return AppConfig.videoUrl(videoFilename);
  }

  /// True for rooms backed by a plain file on the server (upload/download and
  /// any other file-backed type). These are the only rooms the server can
  /// transcode to adaptive HLS — torrent/youtube/external/tv are excluded
  /// because they carry no server-side file to transcode.
  bool get supportsHls =>
      !isExternal &&
      !isTv &&
      !roomType.isTorrent &&
      !roomType.isYoutube &&
      !roomType.isLocal &&
      !roomType.isStream &&
      !roomType.isEmpty &&
      (videoFilename?.isNotEmpty ?? false);

  /// Adaptive-HLS master URL for file rooms — the "Auto" quality that lets
  /// media_kit/libmpv adapt across the server's bitrate ladder. Null for rooms
  /// that can't be served as HLS.
  String? get hlsUrl => supportsHls ? AppConfig.hlsUrl(slug) : null;

  /// A single pinned-quality HLS variant URL (server ladder index, 0 = highest
  /// quality). Null for rooms that can't be served as HLS.
  String? hlsVariantUrl(int index) =>
      supportsHls ? AppConfig.hlsVariantUrl(slug, index) : null;

  /// A stored full URL (a catalogue poster) is used as-is; a bare filename is a
  /// built-in placeholder served from the host's `/thumbnails/`.
  String? get thumbnailUrl {
    final t = thumbnailFilename;
    if (t != null && (t.startsWith('http://') || t.startsWith('https://'))) {
      return t;
    }
    return AppConfig.thumbnailUrl(t);
  }

  String? get subtitleUrl => AppConfig.subtitleUrl(subtitleFilename);

  Room copyWith({
    int? viewerCount,
    String? externalUrl,
    String? subtitleFilename,
    int? groupId,
    bool? hostOnly,
    DateTime? startsAt,
    bool clearStartsAt = false,
    int? currentEpisodeId,
    String? videoFilename,
    bool clearVideoFilename = false,
    double? lastPosition,
    int? videoSize,
    bool clearVideoSize = false,
  }) => Room(
    id: id,
    name: name,
    slug: slug,
    roomType: roomType,
    hasPassword: hasPassword,
    isUserCreated: isUserCreated,
    viewCount: viewCount,
    viewerCount: viewerCount ?? this.viewerCount,
    reactions: reactions,
    externalUrl: externalUrl ?? this.externalUrl,
    videoFilename: clearVideoFilename ? null : (videoFilename ?? this.videoFilename),
    thumbnailFilename: thumbnailFilename,
    subtitleFilename: subtitleFilename ?? this.subtitleFilename,
    viewCountLabel: viewCountLabel,
    createdAgo: createdAgo,
    category: category,
    magnet: magnet,
    imdbId: imdbId,
    episodeTitle: episodeTitle,
    groupId: groupId ?? this.groupId,
    createdBy: createdBy,
    hostOnly: hostOnly ?? this.hostOnly,
    startsAt: clearStartsAt ? null : (startsAt ?? this.startsAt),
    lastPosition: lastPosition ?? this.lastPosition,
    currentEpisodeId: currentEpisodeId ?? this.currentEpisodeId,
    videoSize: clearVideoSize ? null : (videoSize ?? this.videoSize),
    streamUrl: streamUrl,
    streamKind: streamKind,
    streamSource: streamSource,
    videoMode: videoMode,
  );

  @override
  List<Object?> get props => [
    id,
    slug,
    name,
    roomType,
    hasPassword,
    viewerCount,
    externalUrl,
    subtitleFilename,
    reactions,
    groupId,
    hostOnly,
    startsAt,
    currentEpisodeId,
    videoFilename,
    videoSize,
    streamUrl,
  ];
}
