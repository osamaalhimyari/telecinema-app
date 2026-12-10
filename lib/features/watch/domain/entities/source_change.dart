import 'playback_sync.dart';
import 'room_extras.dart';

/// Emitted when an external room switches its embed URL, or when a series
/// room switches episodes ([episode] is then set). Carries the fresh, reset
/// playback state along with the new URL.
class SourceChange {
  const SourceChange({required this.url, required this.sync, this.episode});

  final String url;
  final PlaybackSync sync;

  /// Set when this is an episode switch in a series room.
  final EpisodeChange? episode;

  factory SourceChange.fromJson(Map<String, dynamic> json) => SourceChange(
    url: (json['url'] ?? '').toString(),
    sync: PlaybackSync.fromJson(json),
    episode: EpisodeChange.fromJson(json),
  );
}
