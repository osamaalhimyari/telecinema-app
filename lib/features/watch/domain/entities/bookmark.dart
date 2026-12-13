import 'package:equatable/equatable.dart';

class Bookmark extends Equatable {
  const Bookmark({
    required this.id,
    required this.position,
    this.name,
    this.episodeId,
  });

  final String id;
  final Duration position;
  final String? name;

  /// The video (episode) this bookmark belongs to, in a room with several
  /// videos. Null in a single-video room and for bookmarks saved before
  /// bookmarks were per video.
  final int? episodeId;

  /// `20:04` / `1:20:04`.
  String get timeLabel {
    String two(int n) => n.toString().padLeft(2, '0');
    final h = position.inHours;
    final m = position.inMinutes.remainder(60);
    final s = two(position.inSeconds.remainder(60));
    return h > 0 ? '$h:${two(m)}:$s' : '${two(m)}:$s';
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'positionMs': position.inMilliseconds,
    if (name != null) 'name': name,
    if (episodeId != null) 'episodeId': episodeId,
  };

  factory Bookmark.fromJson(Map<String, dynamic> json) => Bookmark(
    id: json['id'] as String,
    position: Duration(milliseconds: json['positionMs'] as int),
    name: json['name'] as String?,
    episodeId: (json['episodeId'] as num?)?.toInt(),
  );

  @override
  List<Object?> get props => [id, position, name, episodeId];
}
