import 'package:equatable/equatable.dart';

import '/features/rooms/domain/entities/room.dart';
import '../../domain/entities/chat_message.dart';
import '../../domain/entities/hls_quality.dart';
import '../../domain/entities/playback_sync.dart';
import '../../domain/entities/presence_user.dart';
import '../../domain/entities/subtitle_settings.dart';

/// `noAccess`: the room doesn't exist for this user, or they aren't (or are no
/// longer) a member of its group.
enum WatchPhase { initializing, locked, ready, deleted, noAccess, error }

class WatchState extends Equatable {
  const WatchState({
    this.phase = WatchPhase.initializing,
    this.room,
    this.errorKey,
    this.unlockBusy = false,
    this.unlockErrorKey,
    this.isPlaying = false,
    this.playbackRate = 1.0,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.isBuffering = false,
    this.videoReady = false,
    this.videoError = false,
    this.videoAspectRatio = 16 / 9,
    this.preparingTorrent = false,
    this.viewerCount = 0,
    this.presence = const [],
    this.waiting = const [],
    this.messages = const [],
    this.sessionReactions = const [],
    this.typingUsers = const {},
    this.externalUrl,
    this.resyncTick = 0,
    this.subtitleUrl,
    this.subtitleSettings = const SubtitleSettings.defaults(),
    this.lastSync,
    this.bookmarkVersion = 0,
    this.controlsLocked = false,
    this.qualities = const [],
    this.needsLocalFile = false,
    this.importingLocal = false,
    this.syncOffsetSeconds = 0,
  });

  final WatchPhase phase;
  final Room? room;
  final String? errorKey;

  // Password gate
  final bool unlockBusy;
  final String? unlockErrorKey;

  // Playback (file rooms)
  final bool isPlaying;
  final double playbackRate;
  final Duration position;
  final Duration duration;
  final bool isBuffering;
  final bool videoReady;
  final bool videoError;

  /// Real video aspect ratio (width / height) once known, else 16:9. Drives the
  /// portrait player height so the video isn't boxed into a fixed half-screen.
  final double videoAspectRatio;

  /// True while the on-device torrent engine is resolving the magnet (fetching
  /// swarm metadata) before the player can open the local stream URL.
  final bool preparingTorrent;

  // Social
  final int viewerCount;
  final List<PresenceUser> presence;

  /// Viewers currently holding the room paused (buffer gate).
  final List<PresenceUser> waiting;
  final List<ChatMessage> messages;

  /// Custom emoji added via the reaction bar's `+` this session (on top of the
  /// room's server-defined palette). Lives in shared state so the portrait and
  /// fullscreen reaction bars show the same list — adding one in either appears
  /// in both.
  final List<String> sessionReactions;

  /// Other viewers currently typing a chat message, `socketId → display name`.
  /// Each entry auto-expires in the cubit so it can never get stuck on a lost
  /// "stopped typing" signal.
  final Map<String, String> typingUsers;

  // External (embed) rooms
  final String? externalUrl;

  /// Bumped to ask the WebView to reload at the authoritative position.
  final int resyncTick;
  final String? subtitleUrl;

  /// The room's shared subtitle display settings (timing offset, weight, size),
  /// synchronized across every client.
  final SubtitleSettings subtitleSettings;

  /// The last authoritative sync — drives the virtual playhead for the
  /// subtitle overlay on external (embed) rooms, where we can't read the
  /// iframe's real position.
  final PlaybackSync? lastSync;

  /// Incremented each time bookmarks change so UI that depends on them can
  /// rebuild even though bookmarks are stored outside [WatchState].
  final int bookmarkVersion;

  /// Per-user, local-only touch lock. When true, the video's tap layer and
  /// playback controls are disabled (so a faulty screen's ghost-touches can't
  /// play/pause/seek) — emoji, chat and the mic stay fully usable. Never synced
  /// to other viewers.
  final bool controlsLocked;

  /// The adaptive-HLS variants the server actually offers for this room, parsed
  /// from its `master.m3u8` (highest quality first). Empty until fetched or for
  /// non-HLS rooms; the quality menu shows "Auto" + "Original" regardless and
  /// fills in these pinned rungs once known.
  final List<HlsQuality> qualities;

  /// For a `local` room with no on-device copy yet: true drives the
  /// "provide your file" gate over the player. Cleared once the viewer supplies
  /// (or imports) their copy, or chooses to watch online.
  final bool needsLocalFile;

  /// True while the viewer's picked local file is being copied into the cache
  /// (shows a spinner in the gate).
  final bool importingLocal;

  /// Per-viewer, LOCAL-ONLY playback offset in seconds, added when applying the
  /// room's synced position and subtracted when broadcasting this device's own
  /// controls. Lets a viewer whose file differs slightly (e.g. a longer intro)
  /// nudge their picture into alignment without moving anyone else. Never synced.
  final double syncOffsetSeconds;

  bool get isExternal => room?.isExternal ?? false;

  /// Live-TV room — plays a remote HLS stream natively; no scrub/seek timeline.
  bool get isLive => room?.isTv ?? false;

  bool get someoneWaiting => waiting.isNotEmpty;

  WatchState copyWith({
    WatchPhase? phase,
    Room? room,
    String? errorKey,
    bool? unlockBusy,
    String? unlockErrorKey,
    bool clearUnlockError = false,
    bool? isPlaying,
    double? playbackRate,
    Duration? position,
    Duration? duration,
    bool? isBuffering,
    bool? videoReady,
    bool? videoError,
    double? videoAspectRatio,
    bool? preparingTorrent,
    int? viewerCount,
    List<PresenceUser>? presence,
    List<PresenceUser>? waiting,
    List<ChatMessage>? messages,
    List<String>? sessionReactions,
    Map<String, String>? typingUsers,
    String? externalUrl,
    int? resyncTick,
    String? subtitleUrl,
    SubtitleSettings? subtitleSettings,
    PlaybackSync? lastSync,
    int? bookmarkVersion,
    bool? controlsLocked,
    List<HlsQuality>? qualities,
    bool? needsLocalFile,
    bool? importingLocal,
    double? syncOffsetSeconds,
  }) {
    return WatchState(
      phase: phase ?? this.phase,
      room: room ?? this.room,
      errorKey: errorKey ?? this.errorKey,
      unlockBusy: unlockBusy ?? this.unlockBusy,
      unlockErrorKey: clearUnlockError
          ? null
          : (unlockErrorKey ?? this.unlockErrorKey),
      isPlaying: isPlaying ?? this.isPlaying,
      playbackRate: playbackRate ?? this.playbackRate,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      isBuffering: isBuffering ?? this.isBuffering,
      videoReady: videoReady ?? this.videoReady,
      videoError: videoError ?? this.videoError,
      videoAspectRatio: videoAspectRatio ?? this.videoAspectRatio,
      preparingTorrent: preparingTorrent ?? this.preparingTorrent,
      viewerCount: viewerCount ?? this.viewerCount,
      presence: presence ?? this.presence,
      waiting: waiting ?? this.waiting,
      messages: messages ?? this.messages,
      sessionReactions: sessionReactions ?? this.sessionReactions,
      typingUsers: typingUsers ?? this.typingUsers,
      externalUrl: externalUrl ?? this.externalUrl,
      resyncTick: resyncTick ?? this.resyncTick,
      subtitleUrl: subtitleUrl ?? this.subtitleUrl,
      subtitleSettings: subtitleSettings ?? this.subtitleSettings,
      lastSync: lastSync ?? this.lastSync,
      bookmarkVersion: bookmarkVersion ?? this.bookmarkVersion,
      controlsLocked: controlsLocked ?? this.controlsLocked,
      qualities: qualities ?? this.qualities,
      needsLocalFile: needsLocalFile ?? this.needsLocalFile,
      importingLocal: importingLocal ?? this.importingLocal,
      syncOffsetSeconds: syncOffsetSeconds ?? this.syncOffsetSeconds,
    );
  }

  @override
  List<Object?> get props => [
    phase,
    room,
    errorKey,
    unlockBusy,
    unlockErrorKey,
    isPlaying,
    playbackRate,
    position,
    duration,
    isBuffering,
    videoReady,
    videoError,
    videoAspectRatio,
    preparingTorrent,
    viewerCount,
    presence,
    waiting,
    messages,
    sessionReactions,
    typingUsers,
    externalUrl,
    resyncTick,
    subtitleUrl,
    subtitleSettings,
    lastSync,
    bookmarkVersion,
    controlsLocked,
    qualities,
    needsLocalFile,
    importingLocal,
    syncOffsetSeconds,
  ];
}
