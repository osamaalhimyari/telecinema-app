import 'package:equatable/equatable.dart';

import '/features/rooms/domain/entities/room.dart';
import '../../domain/entities/chat_message.dart';
import '../../domain/entities/hls_quality.dart';
import '../../domain/entities/playback_sync.dart';
import '../../domain/entities/presence_user.dart';
import '../../domain/entities/room_extras.dart';
import '../../domain/entities/subtitle_look.dart';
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
    this.transferTo,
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
    this.autoNextIn,
    this.replayOn = false,
    this.subtitleLook = const SubtitleLook(),
    this.permissions,
    this.personalSubtitle = false,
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

  /// Set once when someone takes everyone to another room: the room to open
  /// (its slug and name).
  final ({String slug, String name})? transferTo;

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

  /// Seconds before the room moves to the next episode by itself (the video
  /// ended); null when no countdown is running.
  final int? autoNextIn;

  /// "Replay reactions": recorded chat + reactions fly over the video at the
  /// moment they were sent. Remembered on this device.
  final bool replayOn;

  /// Subtitles hidden / shown and their background, on this device only.
  final SubtitleLook subtitleLook;

  /// The members' privileges from `room_host`; null from an older server
  /// (then only host-only matters, see [can]).
  final RoomPermissions? permissions;

  /// True while this viewer watches with their own subtitle (on this device
  /// only); [subtitleUrl] is then that file, not the room's general one.
  final bool personalSubtitle;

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

  /// The name shown beside the room name in the top bar: the current
  /// episode's title in a series room, else a readable name from the room's
  /// video file. Null when there is nothing meaningful to show (no video, or
  /// a server-generated file name).
  String? get videoNameLabel {
    final r = room;
    if (r == null) return null;
    if (r.isSeries) {
      final cur = currentEpisode;
      if (cur != null) {
        final title = cur.title.trim();
        return title.isNotEmpty ? title : '${cur.position}';
      }
    }
    // A room made from one episode: its title (`S1E1 (Pilot)`).
    final first = r.episodeTitle?.trim() ?? '';
    if (first.isNotEmpty) return first;
    return readableVideoName(r.videoFilename, slug: r.slug);
  }

  /// Turns a stored video file name into a readable title: the last path
  /// segment without its extension, dots / underscores as spaces. Null for
  /// names the server generated (`<slug>.mp4`, `<slug>-1a2b3c4d.mp4`,
  /// `<slug>-ep-…`, `shared-…`) or random-looking ids.
  static String? readableVideoName(String? filename, {String? slug}) {
    var name = (filename ?? '').trim();
    if (name.isEmpty) return null;
    name = name.split(RegExp(r'[/\\]')).last;
    // The extension: a short tail with a letter (`.mkv`, `.mp4`), not `.2020`.
    name = name.replaceFirst(RegExp(r'\.(?=[a-z0-9]{2,5}$)[0-9]*[a-z][a-z0-9]*$', caseSensitive: false), '');
    final lower = name.toLowerCase();
    final s = (slug ?? '').toLowerCase();
    if (s.isNotEmpty && lower == s) return null;
    // `<slug>-<hex>`, `<slug>-ep-<hex>`, `shared-<hex>` (what the server names).
    final prefix = s.isEmpty ? 'shared' : '(?:${RegExp.escape(s)}|shared)';
    if (RegExp('^$prefix(?:-ep)?-[0-9a-f-]{8,}\$').hasMatch(lower)) return null;
    // A bare id: hex / uuid.
    if (RegExp(r'^[0-9a-f-]{8,}$').hasMatch(lower) && RegExp(r'\d').hasMatch(lower)) return null;
    final readable = name.replaceAll(RegExp(r'[._]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return readable.isEmpty ? null : readable;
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

  /// What this viewer may do: everything for the host; otherwise their own
  /// set from `room_host`, else "all members". An older server sends no
  /// privileges (or none arrived yet): playback follows host-only, the
  /// general subtitle is open to everyone, adding/editing/deleting is the host's.
  bool can(RoomAction action) {
    if (isHost) return true;
    final p = permissions;
    if (p == null) {
      return switch (action) {
        RoomAction.control => !hostOnly,
        RoomAction.subtitles => true,
        _ => false,
      };
    }
    return p.forUser(myUserId).can(action);
  }

  /// Whether this viewer may play / pause / seek / change speed, switch
  /// episode and run a ready check.
  bool get canControl => can(RoomAction.control);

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
    ({String slug, String name})? transferTo,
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
    int? autoNextIn,
    bool clearAutoNext = false,
    bool? replayOn,
    SubtitleLook? subtitleLook,
    RoomPermissions? permissions,
    bool? personalSubtitle,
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
      transferTo: transferTo ?? this.transferTo,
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
      autoNextIn: clearAutoNext ? null : (autoNextIn ?? this.autoNextIn),
      replayOn: replayOn ?? this.replayOn,
      subtitleLook: subtitleLook ?? this.subtitleLook,
      permissions: permissions ?? this.permissions,
      personalSubtitle: personalSubtitle ?? this.personalSubtitle,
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
    transferTo,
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
    autoNextIn,
    replayOn,
    subtitleLook,
    permissions,
    personalSubtitle,
  ];
}
