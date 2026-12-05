import 'package:equatable/equatable.dart';

import '/core/config/app_config.dart';
import 'room_type.dart';

/// A "share a copy" link for a room (`POST /api/rooms/:slug/share-link`).
/// Whoever opens [url] (`<host>/r/<token>`) can copy the room into one of
/// their own groups.
class RoomShareLink extends Equatable {
  const RoomShareLink({required this.token, required this.url});

  final String token;
  final String url;

  @override
  List<Object?> get props => [token, url];
}

/// What a copy-room link shows before copying (`GET /api/rooms/shared/:token`).
class SharedRoomPreview extends Equatable {
  const SharedRoomPreview({
    required this.name,
    required this.roomType,
    this.thumbnailFilename,
    this.category,
  });

  final String name;
  final RoomType roomType;
  final String? thumbnailFilename;
  final String? category;

  /// Same rule as `Room.thumbnailUrl`: a stored full URL (a catalogue poster)
  /// is used as-is; a bare filename is served from the host's `/thumbnails/`.
  String? get thumbnailUrl {
    final t = thumbnailFilename;
    if (t != null && (t.startsWith('http://') || t.startsWith('https://'))) {
      return t;
    }
    return AppConfig.thumbnailUrl(t);
  }

  @override
  List<Object?> get props => [name, roomType, thumbnailFilename, category];
}
