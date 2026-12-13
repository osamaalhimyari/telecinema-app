import 'package:equatable/equatable.dart';

import '/features/rooms/domain/entities/room.dart';
import '../../domain/entities/chat_message.dart';
import '../../domain/entities/hls_quality.dart';
import '../../domain/entities/playback_sync.dart';
import '../../domain/entities/presence_user.dart';
import '../../domain/entities/room_extras.dart';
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
    this.videoReplaced = false,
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
    this.myUserId,
    this.hands = const [],
    this.hostUserIds = const [],
    this.readyCheck,
    this.resumeOffer,
    this.rsvp = const [],
    this.episodes = const [],
    this.episodeTask,
    this.replayOn = false,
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

  /// The room got a new video (an empty room filled, or a stream link
  /// replaced): the page re-opens the room so everything reloads.
  final bool videoReplaced;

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

  /// The signed-in user's id (null for guests) — drives host / manager checks.
  final int? myUserId;

  /// Viewers with a raised hand (`hands`), keyed by socket id.
  final List<RaisedHand> hands;

  /// User ids allowed to control playback when the room is host-only
  /// (the creator; the group owner only for a room without one), from
  /// `room_host`.
  final List<int> hostUserIds;

  /// The running ready check, or null.
  final ReadyCheck? readyCheck;

  /// "Continue from" offer (seconds) for the first viewer of a fresh room.
  final double? resumeOffer;

  /// "Who's coming" answers for a scheduled room.
  final List<RsvpItem> rsvp;

  /// Episodes of a series room, ordered by position (empty for a plain room).
  final List<Episode> episodes;

  /// An "add episode" upload / link download in progress, or null.
  final EpisodeTask? episodeTask;

  /// "Replay reactions": recorded chat + reactions fly over the video at the
  /// moment they were sent. Remembered on this device.
  final bool replayOn;

  /// The episode now playing, from [episodes] (null when unknown / not a series).
  Episode? get currentEpisode {
    final id = room?.currentEpisodeId;
    if (id == null) return null;
    for (final e in episodes) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// The name of the video now playing when the room has several: its title,
  /// or its number in the list when it has none. Null in a single-video room.
  String? get currentVideoLabel {
    if (episodes.length < 2) return null;
    final cur = currentEpisode;
    if (cur == null) return null;
    final title = cur.title.trim();
    return title.isNotEmpty ? title : '${cur.position}';
  }

  /// The episode before / after the current one, by position.
  Episode? get previousEpisode => _neighbour(-1);
  Episode? get nextEpisode => _neighbour(1);

  Episode? _neighbour(int step) {
    final cur = currentEpisode;
    if (cur == null) return null;
    final i = episodes.indexOf(cur) + step;
    return (i >= 0 && i < episodes.length) ? episodes[i] : null;
  }

  bool get hostOnly => room?.hostOnly ?? false;

  /// True when this user is the room's host — its creator. Only for a room
  /// with no recorded creator is the server's `room_host` list trusted (it
  /// then names the group owner as a fallback).
  bool get isHost {
    final me = myUserId;
    if (me == null) return false;
    final creator = room?.createdBy;
    if (creator != null) return creator == me;
    return hostUserIds.contains(me);
  }

  /// Whether this viewer may play / pause / seek / change speed.
  bool get canControl => !hostOnly || isHost;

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
    bool? videoReplaced,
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
    bool clearSubtitleUrl = false,
    SubtitleSettings? subtitleSettings,
    PlaybackSync? lastSync,
    int? bookmarkVersion,
    bool? controlsLocked,
    List<HlsQuality>? qualities,
    bool? needsLocalFile,
    bool? importingLocal,
    double? syncOffsetSeconds,
    int? myUserId,
    List<RaisedHand>? hands,
    List<int>? hostUserIds,
    ReadyCheck? readyCheck,
    bool clearReadyCheck = false,
    double? resumeOffer,
    bool clearResumeOffer = false,
    List<RsvpItem>? rsvp,
    List<Episode>? episodes,
    EpisodeTask? episodeTask,
    bool clearEpisodeTask = false,
    bool? replayOn,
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
      videoReplaced: videoReplaced ?? this.videoReplaced,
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
      subtitleUrl: clearSubtitleUrl ? null : (subtitleUrl ?? this.subtitleUrl),
      subtitleSettings: subtitleSettings ?? this.subtitleSettings,
      lastSync: lastSync ?? this.lastSync,
      bookmarkVersion: bookmarkVersion ?? this.bookmarkVersion,
      controlsLocked: controlsLocked ?? this.controlsLocked,
      qualities: qualities ?? this.qualities,
      needsLocalFile: needsLocalFile ?? this.needsLocalFile,
      importingLocal: importingLocal ?? this.importingLocal,
      syncOffsetSeconds: syncOffsetSeconds ?? this.syncOffsetSeconds,
      myUserId: myUserId ?? this.myUserId,
      hands: hands ?? this.hands,
      hostUserIds: hostUserIds ?? this.hostUserIds,
      readyCheck: clearReadyCheck ? null : (readyCheck ?? this.readyCheck),
      resumeOffer: clearResumeOffer ? null : (resumeOffer ?? this.resumeOffer),
      rsvp: rsvp ?? this.rsvp,
      episodes: episodes ?? this.episodes,
      episodeTask: clearEpisodeTask ? null : (episodeTask ?? this.episodeTask),
      replayOn: replayOn ?? this.replayOn,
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
    videoReplaced,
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
    myUserId,
    hands,
    hostUserIds,
    readyCheck,
    resumeOffer,
    rsvp,
    episodes,
    episodeTask,
    replayOn,
  ];
}
