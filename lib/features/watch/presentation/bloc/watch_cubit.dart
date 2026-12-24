import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show HapticFeedback, SystemSound, SystemSoundType;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';

import '/core/auth/auth_session.dart';
import '/core/config/app_config.dart';
import '/core/constants/app_constants.dart';
import '/core/errors/exceptions.dart';
import '/core/errors/failures.dart';
import '/core/livetv/live_stream.dart';
import '/core/livetv/live_stream_resolver.dart';
import '/core/localization/app_localizations.dart';
import '/core/localization/translation_keys.dart';
import '/core/services/locale_service.dart';
import '/features/ai/domain/moby.dart';
import '/features/cache/data/cache_manager.dart';
import '/features/imdb/data/imdb_episode_names.dart';
import '/features/topcinema/data/topcinema_next_episode.dart';
import '/features/emojis/domain/services/reaction_haptics.dart';
import '/features/operations/presentation/bloc/operations_cubit.dart';
import '/features/rooms/data/datasources/rooms_remote_datasource.dart';
import '/features/rooms/domain/entities/download_progress.dart';
import '/features/rooms/domain/usecases/download_progress_usecase.dart';
import '/features/rooms/domain/usecases/delete_room_usecase.dart';
import '/features/rooms/domain/usecases/get_room_usecase.dart';
import '/features/rooms/domain/usecases/move_room_usecase.dart';
import '/features/rooms/domain/usecases/unlock_room_usecase.dart';
import '/features/rooms/domain/usecases/upload_subtitle_usecase.dart';
import '/features/rooms/domain/usecases/upload_voice_usecase.dart';
import '/features/rooms/domain/entities/room.dart';
import '/features/rooms/domain/entities/room_type.dart';
import '/features/subtitles/data/subtitle_text.dart';
import '/injections/injection.dart';
import '/logic/auth/auth_cubit.dart';
import '/logic/favorites/favorites_cubit.dart';
import '/logic/identity/identity_cubit.dart';
import '/logic/storage/key_value_storage.dart';
import '/logic/storage/shared_prefs_storage.dart';
import '../../domain/entities/bookmark.dart';
import '../../domain/entities/chat_message.dart';
import '../../domain/entities/draw_event.dart';
import '../../domain/entities/hls_quality.dart';
import '../../domain/entities/playback_sync.dart';
import '../../domain/entities/presence_notice.dart';
import '../../domain/entities/presence_user.dart';
import '../../domain/entities/reaction_event.dart';
import '../../domain/entities/room_extras.dart';
import '../../domain/entities/source_change.dart';
import '../../domain/entities/subtitle_look.dart';
import '../../domain/entities/subtitle_settings.dart';
import '../../domain/entities/typing_event.dart';
import '../../domain/repositories/watch_repository.dart';
import '../../data/datasources/room_extras_remote_datasource.dart';
import '../../data/datasources/torrent_engine.dart';
import 'auto_next_episode.dart';
import 'watch_state.dart';

/// The synchronized-room brain. Owns the libmpv-backed [Player] for file rooms,
/// applies the server's authoritative `sync` (extrapolated for latency) and
/// reports local buffering so the room's wait-gate can pause everyone. External
/// (embed) rooms have no player — they reload the WebView on resync / source
/// change instead.
class WatchCubit extends Cubit<WatchState> {
  WatchCubit(
    this._repo,
    this._getRoom,
    this._unlockRoom,
    this._deleteRoom,
    this._uploadSubtitle,
    this._uploadVoice,
    this._storage,
    this._torrentEngine,
    this._favorites,
    this._identity,
    this._cache,
    this._liveResolver,
    this._haptics, {
    Moby? moby,
  }) : _moby = moby,
       super(const WatchState()) {
    _autoNextSub = stream.listen((s) => _autoNext.onState(s));
  }

  /// Auto next episode (see [AutoNextEpisode]): the download near the end in
  /// the remembered quality, and the countdown that moves the room on.
  late final AutoNextEpisode _autoNext = AutoNextEpisode(
    read: () => state,
    find: ({required imdbId, required showNames, required season, required episode}) =>
        sl<TopcinemaNextEpisode>().find(imdbId: imdbId, showNames: showNames, season: season, episode: episode),
    episodeName: (imdbId, season, episode) => sl<ImdbEpisodeNames>().nameOf(imdbId, season, episode),
    savedQuality: (imdbId) => sl<TopcinemaNextEpisode>().savedQuality(imdbId),
    addLink: (url, {required title}) => addEpisodeLink(url, title: title),
    // A switched room is paused at where the group stopped in that episode;
    // an automatic switch goes on playing.
    play: (episode) async {
      final error = await playEpisode(episode);
      if (error == null && !isClosed) {
        _repo.sendControl(action: 'play', currentTime: episode.lastPosition ?? 0);
      }
      return error;
    },
    showCountdown: (seconds) {
      if (!isClosed) emit(state.copyWith(autoNextIn: seconds, clearAutoNext: seconds == null));
    },
    say: _mobySay,
    tr: _tr,
  );
  late final StreamSubscription<WatchState> _autoNextSub;

  /// Stops the countdown to the next episode (this phone only).
  void cancelAutoNext() => _autoNext.cancel();

  /// A translated text outside a widget (Moby's own lines in the chat).
  String _tr(String key) => AppLocalizations(sl<LocaleService>().locale).tr(key);

  /// A line in the room chat written by the app in Moby's name.
  void _mobySay(String text) {
    if (!isClosed) _repo.sendChat(text, asMoby: true);
  }

  /// `@moby quality 720`: remembers the quality for this room's series on this
  /// phone and confirms in the chat. No model is asked.
  void _mobyQuality(MobyQuality request) {
    final room = state.room;
    final imdbId = room?.imdbId ?? '';
    if (room == null || imdbId.isEmpty || room.category == 'movies') {
      return _mobySay(_tr(TranslationKeys.mobyQualityNotSeries));
    }
    sl<TopcinemaNextEpisode>().saveQuality(imdbId, request.quality);
    final quality = request.quality;
    _mobySay(
      quality == null
          ? _tr(TranslationKeys.mobyQualityOff)
          : _tr(TranslationKeys.mobyQualitySaved)
                .replaceAll('{quality}', TopcinemaNextEpisode.qualityNames[quality] ?? quality),
    );
  }

  /// The assistant that answers `@moby` in the chat; null turns that off.
  final Moby? _moby;

  /// Whether Moby can be called in this room's chat.
  bool get mobyOn => _moby != null;

  final WatchRepository _repo;
  final GetRoomUseCase _getRoom;
  final UnlockRoomUseCase _unlockRoom;
  final DeleteRoomUseCase _deleteRoom;
  final UploadSubtitleUseCase _uploadSubtitle;
  final UploadVoiceUseCase _uploadVoice;
  final KeyValueStorage _storage;
  final TorrentEngine _torrentEngine;
  final FavoritesCubit _favorites;
  final IdentityCubit _identity;
  final CacheManager _cache;
  final LiveStreamResolver _liveResolver;

  /// Plays the vibration the admin assigned to a reaction emoji. Fired for both
  /// sent and received reactions; silent for emojis with no pattern.
  final ReactionHaptics _haptics;

  Player? _player;

  // ── Live-TV (roomType.tv) ────────────────────────────────────────────────
  /// Unpacked source of a live-TV room (stream URL + headers + channel path).
  /// Null for every other room type.
  LiveStreamRef? _tvRef;

  /// `stream` rooms ask the server for a fresh link once per page.
  bool _streamRefreshTried = false;

  /// Guards against overlapping token refreshes, and caps attempts so a truly
  /// dead channel surfaces an error instead of looping. Reset once the stream
  /// actually plays (position advances).
  bool _tvRefreshing = false;
  int _tvRefreshAttempts = 0;
  static const _tvMaxRefreshAttempts = 2;

  /// The render handle for the [Video] widget. Lives as long as the player.
  VideoController? _videoController;
  VideoController? get videoController => _videoController;

  final List<StreamSubscription<dynamic>> _subs = [];

  /// Subscriptions tied to the *current* [Player] only — kept apart from [_subs]
  /// so they can be torn down and re-created when the player is rebuilt (e.g. a
  /// torrent stream that stalls and falls back to the server stream).
  final List<StreamSubscription<dynamic>> _playerSubs = [];

  Timer? _bufferDebounce;
  bool _reportedBuffering = false;
  PlaybackSync? _pendingSync;

  /// True while the player is fed by the on-device torrent stream (not the
  /// server stream or a plain file), so the stall watchdog only watches that.
  bool _onDeviceTorrent = false;

  /// Whether to use the server's adaptive-HLS transcode for file rooms. Turned
  /// off because the on-demand ffmpeg transcode gets killed by the host — with
  /// it off the app plays the progressive `/video` file directly and the server
  /// never transcodes. Flip to `true` (and re-enable the quality menu) to
  /// restore adaptive HLS + the quality picker. The HLS code is kept intact.
  static const bool _serverHlsEnabled = false;

  /// For a `local` room: set once the viewer chooses to stream the creator's
  /// optional server upload instead of supplying their own file, so re-running
  /// source selection plays the online copy rather than raising the gate.
  bool _watchOnline = false;

  /// Per-viewer local playback offset (see [WatchState.syncOffsetSeconds]).
  double _syncOffset = 0;

  /// Fires when an on-device torrent stream buffers too long without progress —
  /// the phone can't reach the swarm, so we fall back to the server's copy.
  Timer? _torrentStallTimer;
  static const _torrentStallTimeout = Duration(seconds: 20);

  /// Bumped every time a new [Player] is created. Async work captured against an
  /// older generation (a pending seek, a fired stall timer) checks this and bails
  /// instead of acting on a player that has since been disposed/replaced.
  int _playerGeneration = 0;

  /// Transient floating-reaction feed for the overlay (not part of state).
  final _reactions = StreamController<ReactionEvent>.broadcast();

  /// Stale bookmark cache — loaded once from storage, invalidated on any
  /// save/delete/update so the next read re-fetches from disk.
  List<Bookmark>? _cachedBookmarks;
  String? _cachedBookmarkSlug;
  Stream<ReactionEvent> get reactions => _reactions.stream;

  /// Transient drawing-segment feed for the drawing overlay (not part of
  /// state). Carries both relayed strokes and the local echo (id `'me'`).
  final _draw = StreamController<DrawEvent>.broadcast();
  Stream<DrawEvent> get drawings => _draw.stream;

  /// Monotonic counter feeding unique stroke ids for this session.
  int _drawSeq = 0;
  String newStrokeId() =>
      'd${DateTime.now().microsecondsSinceEpoch}-${_drawSeq++}';

  /// Transient feed of *incoming* chat for the fullscreen floating overlay.
  /// (Messages are still appended to `state.messages` for the chat panel.) Our
  /// own sends are floated too, so the sender sees their message in the stream
  /// like any other — see [sendChat].
  final _incomingChat = StreamController<ChatMessage>.broadcast();
  Stream<ChatMessage> get incomingChat => _incomingChat.stream;

  /// Transient "X joined / left" notices, derived by diffing presence lists.
  final _presenceNotices = StreamController<PresenceNotice>.broadcast();
  Stream<PresenceNotice> get presenceNotices => _presenceNotices.stream;

  /// Transient "X raised a hand" alerts for the player banner (someone else's
  /// hand only — the server doesn't send `hand_raised` to the raiser).
  final _handAlerts = StreamController<RaisedHand>.broadcast();
  Stream<RaisedHand> get handAlerts => _handAlerts.stream;

  /// Fires when a playback command was refused because the room is host-only
  /// (by the server's `control_denied`, or locally before sending).
  final _controlDenied = StreamController<void>.broadcast();
  Stream<void> get controlDenied => _controlDenied.stream;

  /// A ready check ended: true when it started playback for everyone.
  final _readyDone = StreamController<bool>.broadcast();
  Stream<bool> get readyDone => _readyDone.stream;

  /// Drops a ready check locally once its `endsAt` passes (in case the final
  /// `ready_done` is missed while disconnected).
  Timer? _readyExpiry;

  /// Keyboard "Enter" asks the chat input to take focus. `true` targets the
  /// fullscreen messages panel, `false` the portrait chat panel.
  final _chatFocus = StreamController<bool>.broadcast();
  Stream<bool> get chatFocusRequests => _chatFocus.stream;
  void requestChatFocus({required bool fullscreen}) {
    if (!_chatFocus.isClosed) _chatFocus.add(fullscreen);
  }

  /// Socket ids seen in the last presence snapshot, plus the snapshot itself, so
  /// the next one can be diffed into join/leave notices. Null until the first
  /// snapshot (our own join), which seeds silently — the people already in the
  /// room are not announced.
  Set<String>? _knownPresenceIds;
  List<PresenceUser> _prevPresence = const [];

  /// Latest video pixel dimensions, used to publish [WatchState.videoAspectRatio]
  /// so the portrait layout can size the player to the real video instead of a
  /// fixed fraction of the screen.
  int? _videoWidth;
  int? _videoHeight;

  Stream<String?> get chatThrottled => _repo.chatThrottled;

  /// Per-message delivery timers, keyed by `clientId`. A pending send that isn't
  /// confirmed before its timer fires is flagged failed (tap to retry).
  final Map<String, Timer> _sendTimers = {};

  /// Monotonic counter feeding unique `clientId`s for this session.
  int _chatSeq = 0;

  static const _sendTimeout = Duration(seconds: 12);

  /// Per-typer safety timers (`socketId → expiry`). A typing entry is dropped
  /// when its timer fires, so a lost "stopped typing" can never strand the
  /// indicator. Re-armed on every refresh.
  final Map<String, Timer> _typingTimers = {};
  static const _typingTtl = Duration(seconds: 5);

  /// Our own outgoing typing state: whether we've told the room we're typing,
  /// when we last (re)sent it, and the idle timer that auto-clears it.
  bool _selfTyping = false;
  DateTime? _selfTypingSentAt;
  Timer? _selfTypingIdle;
  static const _selfTypingResend = Duration(seconds: 2);
  static const _selfTypingIdleTimeout = Duration(seconds: 3);

  // ===========================================================================
  // Lifecycle
  // ===========================================================================

  Future<void> init({Room? room, required String slug}) async {
    var r = room;
    if (r == null) {
      final res = await _getRoom(slug);
      r = res.fold((f) {
        // A private-group room the user can't see comes back as "not found"
        // (the server hides its existence) — show the no-access view instead
        // of a generic error.
        final noAccess =
            f is NotFoundFailure ||
            f.message == 'room_not_found' ||
            f.message == TranslationKeys.errorNotFound;
        emit(
          noAccess
              ? state.copyWith(phase: WatchPhase.noAccess)
              : state.copyWith(phase: WatchPhase.error, errorKey: f.message),
        );
        return null;
      }, (room) => room);
      if (r == null) return;
    }

    emit(
      state.copyWith(
        room: r,
        externalUrl: r.externalUrl,
        subtitleUrl: r.subtitleUrl,
        myUserId: sl<AuthCubit>().state.user?.id,
      ),
    );

    // Opening a room (even a still-locked one) counts as recently watched.
    _favorites.recordRecent(r.slug);

    final unlocked =
        !r.hasPassword ||
        (_storage.getBool(StorageKeys.roomUnlocked(r.slug)) ?? false);
    if (!unlocked) {
      emit(state.copyWith(phase: WatchPhase.locked));
      return;
    }
    _enterRoom();
  }

  Future<void> unlock(String password) async {
    final slug = state.room!.slug;
    emit(state.copyWith(unlockBusy: true, clearUnlockError: true));
    final res = await _unlockRoom(
      UnlockRoomParams(slug: slug, password: password),
    );
    res.fold(
      (f) => emit(state.copyWith(unlockBusy: false, unlockErrorKey: f.message)),
      (ok) {
        if (ok) {
          _storage.setBool(StorageKeys.roomUnlocked(slug), true);
          _enterRoom();
        } else {
          emit(
            state.copyWith(
              unlockBusy: false,
              unlockErrorKey: TranslationKeys.incorrectPassword,
            ),
          );
        }
      },
    );
  }

  void _enterRoom() {
    emit(
      state.copyWith(
        phase: WatchPhase.ready,
        unlockBusy: false,
        clearUnlockError: true,
      ),
    );
    _subscribe();
    final room = state.room!;
    _repo.join(room.slug);
    _startVideoSource();
    if (state.myUserId != null) loadRsvp();
    if (_mayHaveEpisodes) loadEpisodes();
    emit(state.copyWith(subtitleLook: _savedSubtitleLook()));
    if (_storage.getBool(_replayPrefKey) ?? false) {
      emit(state.copyWith(replayOn: true));
      _startReplay();
    }
  }

  /// Selects and opens the right video source for the current room — TV relay,
  /// a finished local cache copy, an on-device torrent stream, or the server
  /// file URL. Factored out of [_enterRoom] so [retryVideo] can re-run it after
  /// a load error without re-subscribing or re-joining the room.
  void _startVideoSource() {
    final room = state.room!;
    if (state.isExternal) return;
    // No video yet: the stage shows the "add video" gate instead of a player.
    if (room.roomType.isEmpty) return;

    // Reset per-attempt quality state; the file-room branch below arms the
    // progressive fallback when it opens an adaptive HLS source.
    _hlsFallbackUrl = null;
    _selectedQualityUrl = null;

    // Live-TV room: play through the server-side HLS relay (`/livetv/:slug`),
    // which fetches the ISP-blocked, header-gated origin stream for us — so the
    // device needs no per-channel headers. We keep the unpacked source ref only
    // for its channel path, used to re-resolve an expired token on-device. No
    // local cache / torrent path applies; sync rides the socket like any other
    // room, only without seeking (handled in `_applyToVideo`).
    if (room.roomType.isTv) {
      final ref = room.liveStream;
      _tvRef = ref;
      if (ref != null && ref.url.isNotEmpty) {
        // On-device: play the channel origin directly with its per-channel
        // headers. When the signed token expires the player errors, and
        // _refreshTvStream re-resolves a fresh origin via the channel's tree path.
        _initVideo(ref.url, httpHeaders: ref.headers, autoplay: true);
      } else {
        emit(state.copyWith(videoError: true));
      }
      return;
    }

    // The per-viewer offset only makes sense while this viewer plays their own
    // file; once that copy is gone (deleted → streaming again) drop it, or the
    // stream would play shifted with no control left to undo it.
    if (_syncOffset != 0 && !canOffsetSync) {
      _syncOffset = 0;
      emit(state.copyWith(syncOffsetSeconds: 0));
    }

    // Prefer a finished local copy: play straight from disk so this viewer never
    // buffers (and never trips the room's wait-for-slowest gate), while sync,
    // chat and reactions keep flowing over the socket exactly as for a stream.
    final cachedPath = _cache.resolvePlayable(room);
    if (cachedPath != null) {
      // media_kit/libmpv wants a proper file:// URI (esp. on Windows/desktop),
      // not a bare path.
      final subPath = _cache.cachedSubtitlePath(CacheManager.keyFor(room));
      if (subPath != null) {
        final url = Uri.file(subPath).toString();
        // A personal subtitle stays on screen; the room's copy is remembered.
        if (state.personalSubtitle) {
          _roomSubtitleUrl = url;
        } else {
          emit(state.copyWith(subtitleUrl: url));
        }
      }
      _initVideo(Uri.file(cachedPath).toString());
      return;
    }

    // A `local` room keeps the video on each device: with no imported copy above
    // and no server file, either stream the creator's optional online upload (if
    // this viewer chose to) or raise the "provide your file" gate. Sync/chat flow
    // over the socket regardless — the server never needs the media.
    if (room.roomType.isLocal) {
      final onlineUrl = room.videoUrl;
      if (_watchOnline && onlineUrl != null && onlineUrl.isNotEmpty) {
        _initVideo(onlineUrl);
        return;
      }
      emit(state.copyWith(needsLocalFile: true));
      return;
    }

    // Torrent rooms stream on-device: each client adds the magnet to its own
    // embedded librqbit engine and plays the resulting local 127.0.0.1 URL.
    // Sync (play/pause/seek/chat/reactions) still flows over the server socket
    // exactly like file rooms — only the *source* differs. Web has no native
    // engine, so it falls back to the server stream (room.videoUrl).
    final magnet = room.magnet;
    if (!kIsWeb &&
        room.roomType.isTorrent &&
        magnet != null &&
        magnet.isNotEmpty) {
      _initTorrentVideo(magnet);
      return;
    }

    // File rooms (upload/download): adaptive HLS lets media_kit/libmpv adapt
    // across the server's quality ladder ("Auto"), but it makes the server
    // transcode on demand with ffmpeg — which the host keeps killing. So HLS is
    // disabled ([_serverHlsEnabled]) and we play the progressive `/video` URL
    // directly; the server never has to transcode. Flip the flag to restore the
    // adaptive-HLS path (and re-enable the quality menu in video_surface.dart).
    final hlsUrl = _serverHlsEnabled ? room.hlsUrl : null;
    if (hlsUrl != null) {
      _hlsFallbackUrl = room.videoUrl;
      // Discover the server's real quality ladder for the pin menu (fire and
      // forget — playback never waits on it, and the menu works without it).
      _loadHlsQualities(hlsUrl);
      _initVideo(hlsUrl);
      return;
    }
    final videoUrl = room.videoUrl;
    if (videoUrl != null) _initVideo(videoUrl);
  }

  /// Whether the per-viewer sync offset is offered: in `local` rooms (everyone
  /// plays their own file), and in `download` rooms while this viewer plays a
  /// copy they attached themselves instead of the server's file.
  bool get canOffsetSync {
    final room = state.room;
    if (room == null) return false;
    if (room.roomType.isLocal) return true;
    return room.roomType == RoomType.download &&
        _cache.isAttachedCopy(CacheManager.keyFor(room));
  }

  /// Title for this room's entry in the cached-videos list — with the episode
  /// title in a series room.
  String get cacheTitle {
    final room = state.room;
    if (room == null) return '';
    final ep = state.currentEpisode;
    return ep == null ? room.name : '${room.name} · ${ep.title}';
  }

  /// A `local`-room viewer supplies their own copy of the file: import it into
  /// the on-device cache, then re-run source selection so it plays from disk.
  /// Only this viewer is affected — nothing is uploaded and no one else is told.
  Future<void> provideLocalFile(String path, {String? name}) async {
    final room = state.room;
    if (room == null) return;
    emit(state.copyWith(importingLocal: true));
    final imported = await _cache.importLocalFile(
      CacheManager.keyFor(room),
      path,
      slug: room.slug,
      title: cacheTitle,
      originalName: name,
    );
    if (isClosed) return;
    if (imported == null) {
      // Import failed (unreadable file / no space): keep the gate up to retry.
      emit(state.copyWith(importingLocal: false));
      return;
    }
    emit(state.copyWith(importingLocal: false, needsLocalFile: false));
    _startVideoSource();
  }

  /// Discards this device's imported copy for a `local` room and re-raises the
  /// provide-file gate so the viewer can pick a different file — recovers from a
  /// wrong pick. Local-only; nothing is uploaded and no one else is affected.
  Future<void> replaceLocalFile() async {
    final room = state.room;
    if (room == null || !room.roomType.isLocal) return;
    await _player?.pause(); // stop the (about-to-be-deleted) file's audio
    _watchOnline = false;
    await _cache.delete(CacheManager.keyFor(room));
    if (isClosed) return;
    emit(state.copyWith(needsLocalFile: true, videoReady: false));
    _startVideoSource();
  }

  /// A `local`-room viewer without their own copy opts to stream the creator's
  /// optional server upload instead. No-op when the room has no online copy.
  void watchOnlineFallback() {
    final room = state.room;
    if (room == null || (room.videoUrl ?? '').isEmpty) return;
    _watchOnline = true;
    emit(state.copyWith(needsLocalFile: false));
    _startVideoSource();
  }

  /// Resolves a torrent magnet to a local stream URL via the embedded engine,
  /// then opens the player on it. Shows a "preparing" state while the swarm
  /// metadata is fetched.
  ///
  /// If the on-device engine can't stream the magnet — no reachable local
  /// peers, an unresolved swarm, or simply no native engine on this platform —
  /// it falls back to the server, which streams the same torrent over
  /// `/stream/:slug`. A video error is surfaced only when neither path works.
  Future<void> _initTorrentVideo(String magnet) async {
    emit(state.copyWith(preparingTorrent: true, videoError: false));
    try {
      final url = await _torrentEngine.resolve(magnet);
      if (isClosed) return;
      emit(state.copyWith(preparingTorrent: false));
      _onDeviceTorrent = true;
      await _initVideo(url);
    } catch (_) {
      if (isClosed) return;
      emit(state.copyWith(preparingTorrent: false));
      await _useServerStream();
    }
  }

  /// Switches a torrent room from the on-device stream to the server's
  /// `/stream/:slug` copy. Used both when the magnet won't resolve and when the
  /// on-device stream stalls (the phone can't reach the swarm). The server
  /// served this torrent when the room was created, so its copy is the reliable
  /// fallback — this is why a room that played on first visit can hang on
  /// re-entry once the local swarm goes cold. Surfaces a video error only when
  /// there is no server URL to fall back to.
  Future<void> _useServerStream() async {
    _torrentStallTimer?.cancel();
    _torrentStallTimer = null;
    _onDeviceTorrent = false;
    if (isClosed) return;
    final serverUrl = state.room?.videoUrl;
    if (serverUrl == null || serverUrl.isEmpty) {
      emit(state.copyWith(videoError: true));
      return;
    }
    // Re-seek the fresh player to wherever the room is *now*. Use lastSync
    // directly (not `?? _pendingSync`): lastSync is updated on every sync, so a
    // stale _pendingSync from before the swap must not win and snap us backward.
    _pendingSync = state.lastSync;
    await _initVideo(serverUrl);
  }

  /// Re-attempts playback after a load error — the "Retry" button on the
  /// "video unavailable" overlay. Re-runs the same source selection used on
  /// entry: for a torrent room this re-resolves the magnet and, failing that,
  /// falls back to the server stream — which is the usual cause of a cold-swarm
  /// "not found" on re-entry. Resumes at the room's current position via the
  /// next socket sync. No-op until a room is loaded.
  void retryVideo() {
    if (state.room == null || state.isExternal) return;
    emit(state.copyWith(videoError: false));
    _startVideoSource();
  }

  /// Re-picks the video source after the on-device copy changed (e.g. the
  /// cached download was deleted): pauses the current player and re-runs source
  /// selection, so playback falls back to streaming. Resumes at this device's
  /// current position (snapshotted like [setQuality]). No-op for embed rooms.
  Future<void> reloadSource() async {
    if (state.room == null || state.isExternal) return;
    final p = _player;
    // Resume where (and as) this device was, so the swap is seamless.
    _pendingSync = PlaybackSync(
      isPlaying: p?.state.playing ?? state.isPlaying,
      currentTime: _canonicalSeconds,
      playbackRate: state.playbackRate,
      serverTime: DateTime.now().millisecondsSinceEpoch,
    );
    await p?.pause();
    if (isClosed) return;
    emit(state.copyWith(videoError: false, videoReady: false));
    _startVideoSource();
  }

  /// Switches the video quality for THIS client only (a quality choice is never
  /// synced to the room). Re-opens the player at the room's current position
  /// with the chosen source — the HLS master ("Auto"), a pinned variant
  /// playlist, or the progressive original. No-op for external rooms or when the
  /// chosen source is already playing.
  Future<void> setQuality(String url) async {
    final room = state.room;
    if (room == null || state.isExternal) return;
    if (url == _selectedQualityUrl) return;

    _selectedQualityUrl = url;
    // Keep the progressive original as a safety net whenever an HLS source is
    // chosen; clear it when the original itself is the selection.
    final original = room.videoUrl;
    _hlsFallbackUrl = (original != null && url != original) ? original : null;
    emit(state.copyWith(videoError: false));
    // A quality change is client-only (never synced to the room), so the LOCAL
    // playhead is the source of truth — not state.lastSync, which only moves on
    // room-wide controls and is stale/null for a solo viewer (that's why it used
    // to jump to the start). Snapshot the current position + play state as a
    // sync stamped "now"; since _applyToVideo extrapolates a *playing* sync by
    // the elapsed time, the ~1-2s the re-open takes is added back automatically,
    // so playback resumes at the exact frame (like YouTube).
    final p = _player;
    _pendingSync = PlaybackSync(
      isPlaying: p?.state.playing ?? state.isPlaying,
      // Snapshot in canonical (room) time; _applyToVideo folds the local offset
      // back in when re-opening, so a nudged viewer resumes at the same frame.
      currentTime: _canonicalSeconds,
      playbackRate: state.playbackRate,
      serverTime: DateTime.now().millisecondsSinceEpoch,
    );
    await _initVideo(url);
  }

  /// Fetches the room's HLS master playlist and parses its variant ladder so the
  /// quality menu reflects exactly what the server offers (which depends on the
  /// server's HLS_RENDITIONS config), rather than assuming a fixed 720/480/240
  /// set. Best-effort: on any failure the menu simply keeps "Auto" + "Original".
  Future<void> _loadHlsQualities(String masterUrl) async {
    try {
      final res = await http.get(
        Uri.parse(masterUrl),
        headers: AuthSession.headersFor(masterUrl),
      );
      if (isClosed || res.statusCode != 200) return;
      final qualities = _parseMasterPlaylist(res.body, Uri.parse(masterUrl));
      if (qualities.isEmpty || isClosed) return;
      emit(state.copyWith(qualities: qualities));
    } catch (_) {
      /* leave the menu with Auto + Original only */
    }
  }

  /// Extracts the variant rungs from a master playlist: each `#EXT-X-STREAM-INF`
  /// line (its `RESOLUTION` height) paired with the URI line that follows it,
  /// resolved to an absolute URL against [masterUri]. Ordered highest-first.
  static List<HlsQuality> _parseMasterPlaylist(String body, Uri masterUri) {
    final lines = body.split('\n');
    final out = <HlsQuality>[];
    for (var i = 0; i < lines.length; i++) {
      if (!lines[i].trimLeft().startsWith('#EXT-X-STREAM-INF:')) continue;
      // The variant URI is the next non-blank, non-comment line.
      String? uri;
      for (var j = i + 1; j < lines.length; j++) {
        final l = lines[j].trim();
        if (l.isEmpty || l.startsWith('#')) continue;
        uri = l;
        break;
      }
      if (uri == null) continue;
      final m = RegExp(r'RESOLUTION=\d+x(\d+)').firstMatch(lines[i]);
      final height = m != null ? (int.tryParse(m.group(1)!) ?? 0) : 0;
      out.add(
        HlsQuality(
          label: height > 0 ? '${height}p' : 'Variant ${out.length + 1}',
          url: masterUri.resolve(uri).toString(),
          height: height,
        ),
      );
    }
    out.sort((a, b) => b.height.compareTo(a.height));
    return out;
  }

  void _subscribe() {
    _subs.addAll([
      _repo.sync.listen(_onSync),
      _repo.forceResync.listen(_onForceResync),
      _repo.chatHistory.listen(_onChatHistory),
      _repo.chat.listen(_onChat),
      _repo.chatThrottled.listen(_onChatThrottled),
      // Re-send anything still queued the moment the connection returns.
      _repo.connected.listen((up) {
        if (up) {
          _flushChatOutbox();
          // An episode switch may have been missed while offline.
          if (_mayHaveEpisodes) loadEpisodes();
        } else {
          // Room-live state is re-sent by the server on rejoin; drop the stale
          // copy so nothing (a hand, a lapsed ready check) gets stuck.
          _readyExpiry?.cancel();
          emit(state.copyWith(hands: const [], clearReadyCheck: true));
        }
      }),
      _repo.hands.listen((h) => emit(state.copyWith(hands: h))),
      _repo.handRaised.listen(_onHandRaised),
      _repo.roomHost.listen(_onRoomHost),
      // `no_permission`: the creator hasn't allowed this (e.g. the room's
      // subtitle settings); anything else is a refused playback command.
      _repo.controlDenied.listen((reason) {
        if (reason == 'no_permission') {
          _notice(TranslationKeys.roomNoPermission);
        } else {
          _denied();
        }
      }),
      _repo.readyCheck.listen(_onReadyCheck),
      _repo.readyDone.listen((started) {
        _readyExpiry?.cancel();
        emit(state.copyWith(clearReadyCheck: true));
        if (!_readyDone.isClosed) _readyDone.add(started);
      }),
      _repo.resumeOffer.listen(_onResumeOffer),
      _repo.rsvp.listen((items) => emit(state.copyWith(rsvp: items))),
      _repo.episodeChanged.listen(_applyEpisode),
      _repo.episodesChanged.listen((_) => loadEpisodes()),
      _repo.viewerCount.listen((n) => emit(state.copyWith(viewerCount: n))),
      _repo.presence.listen(_onPresence),
      _repo.waitState.listen((u) => emit(state.copyWith(waiting: u))),
      _repo.sourceChanged.listen(_onSourceChanged),
      _repo.subtitleChanged.listen((f) {
        // '' = the room (e.g. the new episode) has no subtitle any more.
        _setRoomSubtitle(AppConfig.subtitleUrl(f));
      }),
      _repo.subtitleSettings.listen(_applyRemoteSubtitleSettings),
      _repo.reaction.listen((r) {
        if (!_reactions.isClosed) _reactions.add(r);
        // Incoming reactions are other viewers' only (the server relays to
        // others; our own echo is added directly above), so this never
        // double-fires for the sender.
        _haptics.play(r.emoji);
      }),
      _repo.draw.listen((d) {
        if (!_draw.isClosed) _draw.add(d);
      }),
      _repo.typing.listen(_onTyping),
      _repo.roomDeleted.listen(
        (_) => emit(state.copyWith(phase: WatchPhase.deleted)),
      ),
      _repo.roomVideoReady.listen((_) {
        _player?.pause();
        emit(state.copyWith(videoReplaced: true));
      }),
      _repo.roomTransfer.listen((target) {
        _player?.pause();
        emit(state.copyWith(transferTo: target));
      }),
      _repo.roomMoved.listen((groupId) {
        final room = state.room;
        if (room != null) emit(state.copyWith(room: room.copyWith(groupId: groupId)));
      }),
      _repo.accessRevoked.listen((_) {
        _player?.pause();
        emit(state.copyWith(phase: WatchPhase.noAccess, isPlaying: false));
      }),
    ]);
  }

  // ===========================================================================
  // Video (file rooms)
  // ===========================================================================

  /// The progressive `/video` URL to fall back to once if the current adaptive
  /// HLS source fails to open; null when not applicable (non-file room, the
  /// original is already playing, or we already fell back).
  String? _hlsFallbackUrl;

  /// The source the viewer explicitly picked from the quality menu (HLS master
  /// = "Auto", a variant = a pinned quality, or the progressive original). Null
  /// until they choose — the menu then shows "Auto" as active. Client-only; a
  /// quality choice is never synced to the room.
  String? _selectedQualityUrl;

  /// The source the quality menu should show as active; null means "Auto".
  String? get selectedQualityUrl => _selectedQualityUrl;

  Future<void> _initVideo(
    String url, {
    bool autoplay = false,
    Map<String, String>? httpHeaders,
  }) async {
    // Tear down any previous player first — this method is re-entered when a
    // stalled torrent stream falls back to the server stream (or a live-TV
    // token is refreshed). Clear the handles
    // and show the loading state before disposing, so the UI never paints a
    // disposed controller during the swap.
    for (final s in _playerSubs) {
      await s.cancel();
    }
    _playerSubs.clear();
    final previous = _player;
    if (previous != null) {
      _player = null;
      _videoController = null;
      emit(state.copyWith(videoReady: false));
      await previous.dispose();
    }

    // Forget the previous video's dimensions; the new player's streams refill them.
    _videoWidth = null;
    _videoHeight = null;

    final player = Player(
      configuration: const PlayerConfiguration(
        // A larger demuxer buffer keeps more of the stream cached, so backward
        // seeks land instantly instead of re-downloading.
        bufferSize: 64 * 1024 * 1024,
      ),
    );
    final controller = VideoController(player);
    _player = player;
    _videoController = controller;
    // New player ⇒ new generation; invalidates any seek/stall-timer captured
    // against the player we just replaced.
    _playerGeneration++;

    _tuneNativePlayer(player);
    player.setVolume(videoVolume * 100).catchError((_) {});

    _playerSubs.addAll([
      player.stream.position.listen((p) {
        // Forward progress is proof the stream is healthy: clear any stale error
        // flag — libmpv can emit a transient error on a stream that then plays
        // fine (which is why PiP kept playing while the inline view showed an
        // error). Genuine failures never advance, so this never hides them.
        // For live TV it also re-arms the token-refresh budget: the stream is
        // alive, so a *later* expiry gets a fresh round of refresh attempts.
        if (p > Duration.zero) _tvRefreshAttempts = 0;
        emit(
          state.copyWith(
            position: p,
            videoError: p > Duration.zero ? false : null,
          ),
        );
        _autoNext.onPosition(p);
      }),
      // The video played to its end: the room may move to the next episode.
      player.stream.completed.listen((done) {
        if (done) _autoNext.onEnded();
      }),
      player.stream.duration.listen((d) {
        if (d > Duration.zero) emit(state.copyWith(duration: d));
      }),
      // Real video dimensions → published aspect ratio, so the portrait layout
      // sizes the player to the actual video rather than a fixed half-screen.
      player.stream.width.listen((w) {
        _videoWidth = w;
        _emitAspectRatio();
      }),
      player.stream.height.listen((h) {
        _videoHeight = h;
        _emitAspectRatio();
      }),
      player.stream.playing.listen((playing) {
        // A video that is actually playing cannot be "unavailable".
        emit(
          state.copyWith(
            isPlaying: playing,
            videoError: playing ? false : null,
          ),
        );
      }),
      player.stream.buffering.listen(_onBuffering),
      player.stream.rate.listen((r) => emit(state.copyWith(playbackRate: r))),
      // A real load failure surfaces as "video unavailable"; the progress
      // signals above clear it again the instant the media actually moves — so a
      // stuck stream is reported honestly instead of spinning forever. For live
      // TV, an error usually means the signed token expired → try to refresh it.
      player.stream.error.listen((_) => _onVideoError()),
    ]);

    try {
      // Our own server's media routes are private to group members, so they
      // need the Bearer token; other origins keep their own headers (live TV)
      // or none (file://, the local torrent engine).
      final headers = httpHeaders ?? AuthSession.headersFor(url);
      await player.open(Media(url, httpHeaders: headers), play: autoplay);
      emit(state.copyWith(videoReady: true, videoError: false));
      if (_pendingSync != null) {
        await _applyToVideo(_pendingSync!);
        _pendingSync = null;
      }
      // A subtitle the room already had (or one uploaded before the player was
      // ready) is loaded once the media is open.
      if (state.subtitleUrl != null) {
        await _applySubtitleToPlayer(state.subtitleUrl);
      }
    } catch (_) {
      // open() failed: tear down this player's listeners so they can't keep
      // emitting against a dead player. Leave _player/_videoController in place
      // — the next _initVideo (or close()) cleans them up; nulling them here
      // would race the playback-control methods that read _player.
      for (final s in _playerSubs) {
        await s.cancel();
      }
      _playerSubs.clear();
      _onVideoError();
    }
  }

  /// Central handler for a playback failure. A live-TV room first tries to
  /// refresh its (likely expired) stream token; everything else just surfaces
  /// the error.
  void _onVideoError() {
    if (state.room?.roomType.isTv ?? false) {
      _refreshTvStream();
      return;
    }
    // A stream from a source script may have expired: ask the server once for
    // a fresh link. When it changed, every viewer gets `room_video_ready` and
    // reloads; otherwise the error shows.
    final room = state.room;
    if (room != null && room.roomType.isStream && room.streamSource != null && !_streamRefreshTried) {
      _streamRefreshTried = true;
      emit(state.copyWith(videoError: false, videoReady: false));
      sl<RoomsRemoteDataSource>().refreshStream(room.slug).then(
        (changed) {
          if (isClosed) return;
          // Changed: reload now, even if the `room_video_ready` event is missed.
          emit(changed ? state.copyWith(videoReplaced: true) : state.copyWith(videoError: true));
        },
        onError: (_) {
          if (!isClosed) emit(state.copyWith(videoError: true));
        },
      );
      return;
    }
    // An adaptive-HLS source that failed to open falls back once to the
    // progressive /video stream before surfacing an error, so a transcode
    // hiccup never leaves a file room unplayable.
    final fallback = _hlsFallbackUrl;
    if (fallback != null) {
      _hlsFallbackUrl = null;
      _selectedQualityUrl = fallback;
      _pendingSync = state.lastSync;
      _initVideo(fallback);
      return;
    }
    emit(state.copyWith(videoError: true));
  }

  /// Re-resolves a fresh, currently-valid stream for a live-TV room when its
  /// signed token expires, then re-opens the player on it. The resolver also
  /// persists the new URL to the room, so other viewers (and late joiners) keep
  /// working. Capped at [_tvMaxRefreshAttempts] consecutive tries so a genuinely
  /// dead channel reports an error instead of looping forever; the budget resets
  /// once the stream plays again (see the position listener).
  Future<void> _refreshTvStream() async {
    // A refresh is already underway — don't pile on (and don't flash an error).
    if (_tvRefreshing) return;
    final ref = _tvRef;
    final slug = state.room?.slug;
    if (ref == null ||
        ref.path.isEmpty ||
        slug == null ||
        _tvRefreshAttempts >= _tvMaxRefreshAttempts) {
      emit(state.copyWith(videoError: true));
      return;
    }
    _tvRefreshing = true;
    _tvRefreshAttempts++;
    // Show loading rather than the error card while we re-resolve.
    emit(state.copyWith(videoError: false, videoReady: false));
    LiveStream? fresh;
    try {
      fresh = await _liveResolver.refresh(slug: slug, path: ref.path);
    } catch (_) {
      fresh = null;
    }
    _tvRefreshing = false;
    if (isClosed) return;
    if (fresh == null) {
      emit(state.copyWith(videoError: true));
      return;
    }
    // Replay the freshly-resolved origin on-device with its headers. (The
    // resolver also persisted it to the room, so late joiners get a recent
    // token; each client still re-resolves on its own when needed.)
    _tvRef = LiveStreamRef(url: fresh.url, headers: fresh.headers, path: ref.path);
    await _initVideo(fresh.url, httpHeaders: fresh.headers, autoplay: true);
  }

  /// Loads an external subtitle track into the file-room player (libmpv via
  /// media_kit); a null/empty url clears it. No-op when there is no player
  /// (external/embed rooms render their own overlay instead).
  Future<void> _applySubtitleToPlayer(String? url) async {
    final p = _player;
    if (p == null) return;
    try {
      await p.setSubtitleTrack(
        (url == null || url.isEmpty)
            ? SubtitleTrack.no()
            : SubtitleTrack.uri(url),
      );
      // A freshly-loaded track must inherit the room's current timing offset.
      await _applySubtitleOffsetToPlayer(state.subtitleSettings.offset);
    } catch (_) {
      /* platform without external-subtitle support — ignore */
    }
  }

  /// Shifts the file-room player's subtitles by [offset] seconds via libmpv's
  /// `sub-delay` (positive = later, negative = earlier). No-op on web / embed
  /// rooms (no [NativePlayer]); embed rooms shift their own overlay instead.
  Future<void> _applySubtitleOffsetToPlayer(double offset) async {
    final platform = _player?.platform;
    if (platform is! NativePlayer) return;
    try {
      await platform.setProperty('sub-delay', offset.toString());
    } catch (_) {
      /* property unsupported on this backend — ignore */
    }
  }

  /// Applies a settings update that arrived from another client (or the join
  /// seed): reflect it in state and on the player, without rebroadcasting.
  /// Only remembered while a personal subtitle is on: the room's timing
  /// belongs to the room's file.
  void _applyRemoteSubtitleSettings(SubtitleSettings s) {
    if (state.personalSubtitle) {
      _roomSubtitleSettings = s;
      return;
    }
    emit(state.copyWith(subtitleSettings: s));
    _applySubtitleOffsetToPlayer(s.offset);
  }

  /// Changes the room's shared subtitle settings. Applies locally right away
  /// (instant feedback for the slider) and, when [broadcast] is true, relays
  /// the change so every other client converges. The drag uses
  /// `broadcast: false`; the release uses the default `true`.
  void setSubtitleSettings(SubtitleSettings s, {bool broadcast = true}) {
    emit(state.copyWith(subtitleSettings: s));
    _applySubtitleOffsetToPlayer(s.offset);
    if (broadcast) {
      _repo.setSubtitleSettings(
        offset: s.offset,
        weight: s.weight,
        size: s.size,
      );
    }
  }

  // ---- Subtitle look (this device only) -------------------------------------

  SubtitleLook _savedSubtitleLook() {
    final bg = _storage.getString(StorageKeys.subtitleBackground);
    return SubtitleLook(
      hidden: _storage.getBool(StorageKeys.subtitleHidden) ?? false,
      background: SubtitleBackground.values.firstWhere(
        (b) => b.name == bg,
        orElse: () => SubtitleBackground.dim,
      ),
    );
  }

  /// Hides or shows the subtitles on this device (remembered).
  void setSubtitlesHidden(bool hidden) {
    _storage.setBool(StorageKeys.subtitleHidden, hidden);
    emit(state.copyWith(subtitleLook: state.subtitleLook.copyWith(hidden: hidden)));
  }

  /// The background behind the subtitles on this device (remembered).
  void setSubtitleBackground(SubtitleBackground background) {
    _storage.setString(StorageKeys.subtitleBackground, background.name);
    emit(state.copyWith(subtitleLook: state.subtitleLook.copyWith(background: background)));
  }

  // ---- Personal subtitle (this device only) ---------------------------------

  /// The room's general subtitle while a personal one is shown (to go back).
  String? _roomSubtitleUrl;

  /// The subtitle settings that go with it.
  SubtitleSettings? _roomSubtitleSettings;

  /// The room's general subtitle changed (`subtitle_changed`). Shown at once,
  /// unless this viewer uses their own subtitle: then it's only remembered for
  /// "Use the general subtitle".
  void _setRoomSubtitle(String? url) {
    if (state.personalSubtitle) {
      _roomSubtitleUrl = url;
      return;
    }
    emit(state.copyWith(subtitleUrl: url, clearSubtitleUrl: url == null));
    // External rooms render their own overlay; file rooms hand the track
    // straight to the player.
    if (!state.isExternal) _applySubtitleToPlayer(url);
  }

  /// Shows the subtitle file at [path] for this viewer only — nothing is
  /// uploaded and the others keep the room's subtitle. It starts in sync (the
  /// room's timing belongs to the room's file). Returns null on success, or a
  /// translation key when the file can't be read.
  Future<String?> applyPersonalSubtitle(String path) async {
    final String url;
    try {
      // A UTF-8 copy, so the player and the overlay both read Arabic files.
      final text = decodeSubtitleBytes(await File(path).readAsBytes());
      final ext = path.toLowerCase().endsWith('.vtt') ? 'vtt' : 'srt';
      final dir = await getTemporaryDirectory();
      final copy = File('${dir.path}/personal_${DateTime.now().millisecondsSinceEpoch}.$ext');
      await copy.writeAsString(text, flush: true);
      url = Uri.file(copy.path).toString();
    } catch (_) {
      return TranslationKeys.subtitleApplyFailed;
    }
    if (isClosed) return null;
    if (!state.personalSubtitle) {
      _roomSubtitleUrl = state.subtitleUrl;
      _roomSubtitleSettings = state.subtitleSettings;
    }
    final settings = state.subtitleSettings.copyWith(offset: 0);
    emit(state.copyWith(subtitleUrl: url, personalSubtitle: true, subtitleSettings: settings));
    if (!state.isExternal) _applySubtitleToPlayer(url);
    return null;
  }

  /// The bytes of the subtitle now on screen (the room's or a personal one),
  /// to save on this device. Throws when it can't be read.
  Future<List<int>> currentSubtitleBytes() async {
    final uri = Uri.parse(state.subtitleUrl ?? '');
    if (uri.scheme == 'file') return File.fromUri(uri).readAsBytes();
    final res = await http.get(uri);
    if (res.statusCode != 200) throw ServerException('error_request_failed', statusCode: res.statusCode);
    return res.bodyBytes;
  }

  /// Drops this viewer's own subtitle and returns to the room's general one.
  void useRoomSubtitle() {
    if (!state.personalSubtitle) return;
    final url = _roomSubtitleUrl;
    final settings = _roomSubtitleSettings;
    _roomSubtitleUrl = null;
    _roomSubtitleSettings = null;
    emit(
      state.copyWith(
        personalSubtitle: false,
        subtitleSettings: settings,
        subtitleUrl: url,
        clearSubtitleUrl: url == null,
      ),
    );
    if (!state.isExternal) _applySubtitleToPlayer(url);
  }

  /// Best-effort libmpv tuning for streamed file/torrent playback. No-op on web
  /// (no [NativePlayer]).
  ///
  /// * `hwdec=auto-safe` — decode on the GPU when a known-safe path exists, so
  ///   heavy codecs (H.265/HEVC) and 4K/2160p play smoothly instead of pegging
  ///   the CPU; libmpv falls back to software decoding automatically when the
  ///   hardware can't handle the stream, rather than surfacing "no video". (A
  ///   device whose decoder truly can't do the format still can't play it — the
  ///   real fix there is a 1080p/H.264 source.)
  /// * `cache` + `demuxer-max-back-bytes` — keep a read cache and a generous
  ///   back-buffer so re-seeks within a video don't re-download.
  /// Video volume on this device (0..1).
  double get videoVolume =>
      (double.tryParse(sl<KeyValueStorage>().getString(StorageKeys.videoVolume) ?? '') ?? 1.0).clamp(0.0, 1.0);

  void setVideoVolume(double v) {
    final x = v.clamp(0.0, 1.0);
    sl<KeyValueStorage>().setString(StorageKeys.videoVolume, '$x');
    _player?.setVolume(x * 100).catchError((_) {});
  }

  Future<void> _tuneNativePlayer(Player player) async {
    final platform = player.platform;
    if (platform is! NativePlayer) return;
    try {
      await platform.setProperty('hwdec', 'auto-safe');
      await platform.setProperty('cache', 'yes');
      await platform.setProperty(
        'demuxer-max-back-bytes',
        '${48 * 1024 * 1024}',
      );
    } catch (_) {
      /* property unsupported on this backend — ignore */
    }
  }

  /// Drives the buffer-wait gate from the player's buffering stream.
  void _onBuffering(bool buffering) {
    emit(state.copyWith(isBuffering: buffering));
    final playing = _player?.state.playing ?? false;

    // Report a *sustained* stall so a momentary hiccup doesn't pause the room.
    if (buffering && playing) {
      _bufferDebounce ??= Timer(AppConstants.bufferReportDelay, () {
        if (!_reportedBuffering) {
          _reportedBuffering = true;
          _repo.setBuffering(true);
        }
      });
    } else {
      _bufferDebounce?.cancel();
      _bufferDebounce = null;
      if (_reportedBuffering) {
        _reportedBuffering = false;
        _repo.setBuffering(false);
      }
    }

    _updateTorrentStallWatchdog(buffering);
  }

  /// Runs a one-shot watchdog while an on-device torrent stream is stalled: if
  /// it can't recover within [_torrentStallTimeout], the swarm is unreachable
  /// from this device, so fall back to the server stream. Armed when buffering
  /// begins (and on the paused→playing transition, so a stream that's dead from
  /// the start is still caught once playback is requested). Cancelled the moment
  /// buffering clears — the stream is healthy after all.
  void _armTorrentStallWatchdog() {
    if (!_onDeviceTorrent || _torrentStallTimer != null) return;
    final gen = _playerGeneration;
    _torrentStallTimer = Timer(_torrentStallTimeout, () {
      _torrentStallTimer = null;
      // Only fall back if we're still on the *same* on-device torrent player and
      // it's still stalled — never strand a healthy or already-swapped stream.
      if (gen == _playerGeneration && _onDeviceTorrent && state.isBuffering) {
        _useServerStream();
      }
    });
  }

  void _updateTorrentStallWatchdog(bool buffering) {
    if (buffering) {
      _armTorrentStallWatchdog();
    } else {
      _torrentStallTimer?.cancel();
      _torrentStallTimer = null;
    }
  }

  void _onSync(PlaybackSync s) {
    emit(
      state.copyWith(
        lastSync: s,
        // The room moved on (someone pressed play or seeked): the "continue
        // from" offer no longer applies.
        clearResumeOffer: s.isPlaying || s.currentTime > 5,
      ),
    );
    if (state.isExternal) {
      // Embed rooms can't be seeked cross-origin; the WebView simply tracks
      // the virtual clock (lastSync) for the subtitle overlay.
      emit(
        state.copyWith(isPlaying: s.isPlaying, playbackRate: s.playbackRate),
      );
      return;
    }
    _applyToVideo(s);
  }

  void _onForceResync(PlaybackSync s) {
    emit(state.copyWith(lastSync: s));
    if (state.isExternal) {
      emit(
        state.copyWith(
          isPlaying: s.isPlaying,
          playbackRate: s.playbackRate,
          resyncTick: state.resyncTick + 1,
        ),
      );
    } else {
      _applyToVideo(s);
    }
  }

  void _onSourceChanged(SourceChange change) {
    // A series room switching episode: reload the player on the new file
    // (`episode_changed` follows with the same data and is then a no-op).
    final episode = change.episode;
    if (episode != null && !state.isExternal) {
      _applyEpisode(episode);
      return;
    }
    final url = change.url;
    final s = change.sync;
    _resetReplay();
    // A new video: a personal subtitle (made for the old one) is dropped.
    useRoomSubtitle();
    emit(
      state.copyWith(
        externalUrl: url,
        isPlaying: s.isPlaying,
        playbackRate: s.playbackRate,
        messages: const [],
        resyncTick: state.resyncTick + 1,
        lastSync: s,
      ),
    );
  }

  Future<void> _applyToVideo(PlaybackSync s) async {
    final p = _player;
    if (p == null || !state.videoReady) {
      _pendingSync = s;
      return;
    }
    // If the player is swapped out mid-await (e.g. a torrent→server fallback),
    // bail rather than drive a disposed player.
    final gen = _playerGeneration;
    bool stale() => isClosed || _playerGeneration != gen;

    // Live TV (HLS) can't be frame-synced — every viewer sits at their own live
    // edge, and rate/seek/play-state would only fight the stream. So a live room
    // drives playback locally (autoplay on open); the "together" part — chat,
    // presence, reactions — still flows over the socket. Nothing to apply here.
    if (state.room?.roomType.isTv ?? false) return;

    if (s.playbackRate > 0 && (p.state.rate - s.playbackRate).abs() > 0.01) {
      await p.setRate(s.playbackRate);
      if (stale()) return;
    }
    // Fold in this viewer's local offset: the room timeline is canonical, so a
    // viewer whose file runs ahead/behind plays at effectiveTime + their offset.
    final target = s.effectiveTime() + _syncOffset;
    final current = p.state.position.inMilliseconds / 1000.0;
    if ((target - current).abs() > AppConstants.hardSeekThresholdSeconds) {
      await p.seek(Duration(milliseconds: (target * 1000).round()));
      if (stale()) return;
    }
    if (s.isPlaying && !p.state.playing) {
      // Starting playback on an on-device torrent that may already be dead:
      // arm the stall watchdog now so it's caught even if it never buffers.
      if (_onDeviceTorrent) _armTorrentStallWatchdog();
      await p.play();
      if (stale()) return;
    } else if (!s.isPlaying && p.state.playing) {
      await p.pause();
      if (stale()) return;
    }
    emit(state.copyWith(isPlaying: s.isPlaying, playbackRate: s.playbackRate));
  }

  // ===========================================================================
  // User playback controls (file rooms) — emit `control` to the room
  // ===========================================================================

  double get _seconds => (_player?.state.position.inMilliseconds ?? 0) / 1000.0;

  /// This device's playhead mapped back to the room's canonical timeline (undoes
  /// the local [syncOffsetSeconds]). Everything broadcast to the room uses this
  /// so a viewer's local offset never shifts anyone else.
  double get _canonicalSeconds => _seconds - _syncOffset;

  /// Host-only room and this viewer isn't a host: refuse locally (the server
  /// would refuse too) and tell the UI. Returns true when blocked.
  bool _blocked() {
    if (state.canControl) return false;
    _denied();
    return true;
  }

  void _denied() {
    if (!_controlDenied.isClosed) _controlDenied.add(null);
  }

  Future<void> togglePlay() async {
    if (_blocked()) return;
    final p = _player;
    if (p == null) return;
    if (p.state.playing) {
      await p.pause();
      _repo.sendControl(action: 'pause', currentTime: _canonicalSeconds);
    } else {
      await p.play();
      _repo.sendControl(action: 'play', currentTime: _canonicalSeconds);
    }
  }

  /// Update only the displayed position while the user drags the slider —
  /// avoids spamming `control` events until the drag ends.
  void emitLocalSeekPreview(Duration position) =>
      emit(state.copyWith(position: position));

  Future<void> seekTo(Duration position) async {
    if (_blocked()) return;
    final p = _player;
    if (p == null) return;
    await p.seek(position);
    _repo.sendControl(
      action: 'seek',
      // Broadcast in canonical (room) time — subtract this viewer's local offset.
      currentTime: position.inMilliseconds / 1000.0 - _syncOffset,
    );
  }

  /// Adjusts this viewer's LOCAL playback offset by [deltaSeconds] to realign a
  /// slightly different local file with the room, without moving anyone else.
  /// Purely local: no `control` is emitted, and future room syncs already fold
  /// in the new offset (see [_applyToVideo]). The local player is nudged now so
  /// the change is visible immediately.
  Future<void> nudgeSyncOffset(double deltaSeconds) async {
    _syncOffset += deltaSeconds;
    emit(state.copyWith(syncOffsetSeconds: _syncOffset));
    final p = _player;
    if (p == null) return;
    var target =
        p.state.position + Duration(milliseconds: (deltaSeconds * 1000).round());
    if (target < Duration.zero) target = Duration.zero;
    final dur = p.state.duration;
    if (dur > Duration.zero && target > dur) target = dur;
    await p.seek(target);
  }

  /// Clears this viewer's local sync offset back to 0 (and seeks the player back
  /// by the current offset so the picture returns to the room's timeline).
  Future<void> resetSyncOffset() async {
    if (_syncOffset == 0) return;
    await nudgeSyncOffset(-_syncOffset);
  }

  /// Skip by [delta] (e.g. ±10s), clamped to the video's bounds. Like a manual
  /// seek, this syncs the whole room via the `control` event.
  Future<void> seekBy(Duration delta) async {
    if (_blocked()) return;
    final p = _player;
    if (p == null) return;
    final dur = p.state.duration;
    var target = p.state.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (dur > Duration.zero && target > dur) target = dur;
    await seekTo(target);
  }

  Future<void> setRate(double rate) async {
    if (_blocked()) return;
    final p = _player;
    if (p == null) return;
    await p.setRate(rate);
    emit(state.copyWith(playbackRate: rate));
    _repo.sendControl(action: 'rate', rate: rate);
  }

  /// Recomputes [WatchState.videoAspectRatio] from the latest reported video
  /// dimensions, ignoring the frequent no-op repeats from the player streams.
  void _emitAspectRatio() {
    final w = _videoWidth, h = _videoHeight;
    if (w == null || h == null || w <= 0 || h <= 0) return;
    final ar = w / h;
    if ((state.videoAspectRatio - ar).abs() > 0.001) {
      emit(state.copyWith(videoAspectRatio: ar));
    }
  }

  // ===========================================================================
  // Social + room ops
  // ===========================================================================

  /// Diffs a fresh presence snapshot against the previous one into transient
  /// "X joined / left" notices. The server only sends the full `room_users`
  /// list, so joins/leaves are inferred here. The first snapshot (our own join)
  /// seeds silently; a full id turnover (a reconnect re-keys every socket) also
  /// reseeds without announcing, so nobody is spuriously re-announced.
  void _onPresence(List<PresenceUser> users) {
    emit(state.copyWith(presence: users));

    final newIds = {for (final u in users) u.id};
    final prevIds = _knownPresenceIds;
    final reconnect =
        prevIds != null &&
        prevIds.isNotEmpty &&
        newIds.intersection(prevIds).isEmpty;

    if (prevIds != null && !reconnect) {
      final me = _identity.state;
      for (final u in users) {
        if (!prevIds.contains(u.id) && u.name != me) {
          _emitNotice(PresenceNotice(name: u.name, joined: true));
        }
      }
      for (final u in _prevPresence) {
        if (!newIds.contains(u.id) && u.name != me) {
          _emitNotice(PresenceNotice(name: u.name, joined: false));
        }
      }
    }

    _knownPresenceIds = newIds;
    _prevPresence = users;
  }

  void _emitNotice(PresenceNotice notice) {
    if (!_presenceNotices.isClosed) _presenceNotices.add(notice);
  }

  /// A delivered message from the server (possibly our own, echoed back).
  void _onChat(ChatMessage m) {
    // Our own message coming back: reconcile the optimistic bubble in place
    // (confirm it) instead of appending a duplicate — and don't float it.
    if (m.clientId != null) {
      final idx = state.messages.indexWhere(
        (x) => x.mine && x.clientId == m.clientId,
      );
      if (idx != -1) {
        _sendTimers.remove(m.clientId)?.cancel();
        _voiceOutbox.remove(m.clientId);
        final updated = [...state.messages];
        updated[idx] = m.copyWith(mine: true, status: ChatStatus.sent);
        emit(state.copyWith(messages: updated));
        return;
      }
    }
    // A re-broadcast of something we already have (by server id): ignore.
    if (state.messages.any((x) => x.id == m.id && !x.isPending)) return;

    emit(state.copyWith(messages: _capped([...state.messages, m])));
    if (!_incomingChat.isClosed) _incomingChat.add(m);
  }

  /// The recent-history backlog (sent on join / re-join). It's authoritative for
  /// delivered messages, but must not wipe optimistic messages we're still
  /// trying to send — so we keep any unconfirmed locals the backlog lacks.
  void _onChatHistory(List<ChatMessage> history) {
    final mine = _identity.state;
    final knownIds = {
      for (final m in history) ...[m.id, if (m.clientId != null) m.clientId!],
    };
    final merged = [
      for (final m in history) m.copyWith(mine: m.mine || m.name == mine),
    ];
    for (final local in state.messages) {
      final stillUnsent =
          local.mine &&
          local.isPending &&
          !(local.clientId != null && knownIds.contains(local.clientId));
      if (stillUnsent) merged.add(local);
    }
    emit(state.copyWith(messages: _capped(merged)));
  }

  /// A throttled send: flag the matching optimistic message as failed so the
  /// user can retry it (the snackbar warning is shown separately by the UI).
  void _onChatThrottled(String? clientId) {
    if (clientId != null) _markChatStatus(clientId, ChatStatus.failed);
  }

  List<ChatMessage> _capped(List<ChatMessage> msgs) {
    if (msgs.length <= AppConstants.chatHistoryLimit) return msgs;
    return msgs.sublist(msgs.length - AppConstants.chatHistoryLimit);
  }

  /// Sends [text], showing it immediately as a "sending" bubble. The bubble is
  /// confirmed when the server echoes it back (matched by `clientId`); if that
  /// doesn't happen it stays queued, is re-sent on reconnect, and flips to
  /// "failed" after a timeout so the user can retry. Nothing is ever lost to a
  /// flaky connection.
  void sendChat(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final clientId = '${DateTime.now().microsecondsSinceEpoch}-${_chatSeq++}';
    final msg = ChatMessage.local(
      clientId: clientId,
      name: _identity.state,
      text: trimmed,
      ts: DateTime.now().millisecondsSinceEpoch,
    );
    emit(state.copyWith(messages: _capped([...state.messages, msg])));
    // Float our own message too, so the sender sees it in the fullscreen overlay
    // among everyone else's (the server echo is reconciled in `_onChat`, which
    // returns before re-floating, so it never double-shows).
    if (!_incomingChat.isClosed) _incomingChat.add(msg);
    _dispatchChat(clientId, trimmed);
    final question = Moby.questionIn(trimmed);
    if (question != null) {
      // A request to change the download quality is done by the app itself.
      final quality = Moby.qualityIn(question);
      if (quality != null) {
        _mobyQuality(quality);
      } else {
        unawaited(_askMoby(question));
      }
    }
  }

  /// `@moby …` in the chat: this phone asks the assistant and posts its answer
  /// to the room as Moby's message (so it is asked once, not once per viewer).
  /// When it cannot answer, only the asker sees why.
  Future<void> _askMoby(String question) async {
    final moby = _moby;
    if (moby == null) return;
    final recent = [
      for (final m in state.messages.reversed.where((m) => !m.isVoice && m.text.isNotEmpty).take(Moby.maxChatLines))
        '${m.name}: ${m.text}',
    ].reversed.toList();
    try {
      final answer = await moby.answer(
        question,
        show: state.room?.name,
        episode: state.videoNameLabel,
        recentChat: recent,
      );
      if (isClosed) return;
      _repo.sendChat(answer, asMoby: true);
    } on MobyFailure catch (f) {
      if (isClosed) return;
      final key = switch (f.kind) {
        MobyFailureKind.notSetUp => TranslationKeys.aiNotSetUp,
        MobyFailureKind.busy => TranslationKeys.aiBusy,
        MobyFailureKind.failed => TranslationKeys.aiFailed,
      };
      _notice(key);
    }
  }

  /// Re-sends a failed message (tap-to-retry from the chat UI). A voice message
  /// re-runs its file upload (which re-delivers it); a text message re-emits.
  void retryChat(ChatMessage m) {
    if (!m.mine || m.clientId == null || !m.isPending) return;
    _markChatStatus(m.clientId!, ChatStatus.sending);
    if (m.isVoice) {
      _uploadAndSendVoice(m.clientId!, m.durationMs ?? 0);
      return;
    }
    _dispatchChat(m.clientId!, m.text);
  }

  /// Emits a chat send and (re)arms its delivery timeout.
  void _dispatchChat(String clientId, String text) {
    _repo.sendChat(text, clientId: clientId);
    _sendTimers.remove(clientId)?.cancel();
    _sendTimers[clientId] = Timer(_sendTimeout, () {
      _sendTimers.remove(clientId);
      _markChatStatus(clientId, ChatStatus.failed);
    });
  }

  /// Re-sends every still-pending outgoing message — called when the socket
  /// reconnects. The server dedupes by `clientId`, so re-sends are harmless.
  /// Voice notes re-upload (their file is the delivery); text re-emits.
  void _flushChatOutbox() {
    final pending = state.messages
        .where((m) => m.mine && m.isPending && m.clientId != null)
        .toList();
    for (final m in pending) {
      _markChatStatus(m.clientId!, ChatStatus.sending);
      if (m.isVoice) {
        if (_voiceOutbox.containsKey(m.clientId)) {
          _uploadAndSendVoice(m.clientId!, m.durationMs ?? 0);
        }
      } else {
        _dispatchChat(m.clientId!, m.text);
      }
    }
  }

  /// Records the temp recording path per pending voice message, so a failed
  /// upload can be retried and a reconnect can resume it. Cleared once the clip
  /// is on the server.
  final Map<String, String> _voiceOutbox = {};

  /// Sends a recorded voice clip at [path] ([durationMs] long): shows an
  /// optimistic "sending" voice bubble immediately, uploads the clip, then sends
  /// a chat message referencing it. Mirrors [sendChat]'s confirm/retry lifecycle.
  Future<void> sendVoiceMessage(String path, int durationMs) async {
    if (state.room == null) return;
    final clientId = '${DateTime.now().microsecondsSinceEpoch}-${_chatSeq++}';
    final msg = ChatMessage.localVoice(
      clientId: clientId,
      name: _identity.state,
      durationMs: durationMs,
      ts: DateTime.now().millisecondsSinceEpoch,
    );
    emit(state.copyWith(messages: _capped([...state.messages, msg])));
    _voiceOutbox[clientId] = path;
    await _uploadAndSendVoice(clientId, durationMs);
  }

  /// Uploads the queued clip for [clientId]; on success stamps the bubble with
  /// the server filename and sends the chat event; on failure flags it for retry.
  Future<void> _uploadAndSendVoice(String clientId, int durationMs) async {
    final path = _voiceOutbox[clientId];
    final slug = state.room?.slug;
    if (path == null || slug == null) return;
    // The upload is the whole delivery: the server stores the clip AND
    // broadcasts the chat message to the room. So success here = delivered — no
    // socket send. Time-boxed so a stalled upload flips to "failed" (retryable)
    // instead of spinning forever.
    try {
      final res = await _uploadVoice(
        UploadVoiceParams(
          slug: slug,
          filePath: path,
          clientId: clientId,
          durationMs: durationMs,
          name: _identity.state,
        ),
      ).timeout(const Duration(seconds: 30));
      if (isClosed) return;
      res.fold((_) => _markChatStatus(clientId, ChatStatus.failed), (filename) {
        _voiceOutbox.remove(clientId);
        // Mark our optimistic bubble delivered and attach the clip url. The
        // server's broadcast echo (if/when it arrives) reconciles by clientId
        // and is idempotent — so this never double-shows.
        final idx = state.messages.indexWhere(
          (m) => m.clientId == clientId && m.isPending,
        );
        if (idx != -1) {
          final updated = [...state.messages];
          updated[idx] = updated[idx].copyWith(
            audioUrl: filename,
            status: ChatStatus.sent,
          );
          emit(state.copyWith(messages: updated));
        }
      });
    } catch (_) {
      if (!isClosed) _markChatStatus(clientId, ChatStatus.failed);
    }
  }

  /// Updates the delivery [status] of the pending message with [clientId].
  void _markChatStatus(String clientId, ChatStatus status) {
    final idx = state.messages.indexWhere(
      (m) => m.clientId == clientId && m.isPending,
    );
    if (idx == -1) return;
    final updated = [...state.messages];
    updated[idx] = updated[idx].copyWith(status: status);
    emit(state.copyWith(messages: updated));
  }

  void sendReaction(String emoji) {
    _repo.sendReaction(emoji);
    if (!_reactions.isClosed) {
      _reactions.add(ReactionEvent(emoji: emoji, id: 'me', name: ''));
    }
    _haptics.play(emoji);
  }

  /// Relays one segment of a drawing stroke to the room and echoes it locally
  /// (id `'me'`) so this device's overlay renders the line as it's drawn —
  /// mirroring how [sendReaction] floats the sender's own emoji. [points] are
  /// normalized (0..1) against the player box.
  void sendDraw({
    required String strokeId,
    required String color,
    required List<Offset> points,
    required bool done,
  }) {
    _repo.sendDraw(
      strokeId: strokeId,
      color: color,
      points: [
        for (final p in points) [p.dx, p.dy],
      ],
      done: done,
    );
    if (!_draw.isClosed) {
      _draw.add(
        DrawEvent(
          id: 'me',
          name: '',
          strokeId: strokeId,
          color: color,
          points: points,
          done: done,
        ),
      );
    }
  }

  // ---- typing indicator --------------------------------------------------

  /// A relayed typing signal from another viewer. Tracks the typer with a
  /// safety TTL so a lost `typing:false` can never strand the indicator.
  void _onTyping(TypingEvent e) {
    if (e.id.isEmpty) return;
    _typingTimers.remove(e.id)?.cancel();
    final next = Map<String, String>.from(state.typingUsers);
    if (e.typing && e.name.trim().isNotEmpty) {
      next[e.id] = e.name;
      _typingTimers[e.id] = Timer(_typingTtl, () {
        _typingTimers.remove(e.id);
        if (isClosed) return;
        emit(
          state.copyWith(
            typingUsers: Map<String, String>.from(state.typingUsers)
              ..remove(e.id),
          ),
        );
      });
    } else {
      next.remove(e.id);
    }
    emit(state.copyWith(typingUsers: next));
  }

  /// Called from the chat composers on each keystroke. Announces "I'm typing"
  /// (throttled to one refresh per [_selfTypingResend]) and arms an idle timer
  /// that auto-clears it after [_selfTypingIdleTimeout] of no input — so the
  /// signal stops on its own even if the user just walks away.
  void notifyTyping(String text) {
    if (text.trim().isEmpty) {
      stopTyping();
      return;
    }
    final now = DateTime.now();
    final stale =
        _selfTypingSentAt == null ||
        now.difference(_selfTypingSentAt!) > _selfTypingResend;
    if (!_selfTyping || stale) {
      _selfTyping = true;
      _selfTypingSentAt = now;
      _repo.sendTyping(true);
    }
    _selfTypingIdle?.cancel();
    _selfTypingIdle = Timer(_selfTypingIdleTimeout, stopTyping);
  }

  /// Clears our own typing signal (on send, on empty input, or idle timeout).
  void stopTyping() {
    _selfTypingIdle?.cancel();
    _selfTypingIdle = null;
    if (!_selfTyping) return;
    _selfTyping = false;
    _selfTypingSentAt = null;
    _repo.sendTyping(false);
  }

  /// Adds a custom emoji to this session's reaction palette (shared by the
  /// portrait and fullscreen bars). No-op if it's already present. A new list
  /// instance is emitted so both bars rebuild.
  void addSessionReaction(String emoji) {
    final e = emoji.trim();
    if (e.isEmpty || state.sessionReactions.contains(e)) return;
    emit(state.copyWith(sessionReactions: [...state.sessionReactions, e]));
  }

  void requestResync() {
    if (_blocked()) return;
    _repo.requestResync();
  }

  /// Toggles the per-user touch lock (local only — never sent to the room).
  /// While locked, [VideoSurface] ignores taps on the video and its playback
  /// controls, so a faulty screen can't trigger play/pause/seek.
  void toggleControlsLock() =>
      emit(state.copyWith(controlsLocked: !state.controlsLocked));

  void changeSource(String url) {
    if (_blocked()) return;
    final trimmed = url.trim();
    if (trimmed.isEmpty || !trimmed.startsWith('http')) return;
    _repo.changeSource(trimmed);
  }

  /// Sets the room's general subtitle for everyone (needs the `subtitles`
  /// privilege). A personal subtitle is dropped so the new one shows here too.
  /// Returns null on success, or a translation key on failure.
  Future<String?> uploadSubtitle(String filePath) async {
    if (!state.can(RoomAction.subtitles)) return TranslationKeys.roomNoPermission;
    final res = await _uploadSubtitle(
      UploadSubtitleParams(slug: state.room!.slug, filePath: filePath),
    );
    return res.fold((f) => f.message, (_) {
      useRoomSubtitle();
      return null;
    });
  }

  /// Returns null on success, or a translation key on failure.
  Future<String?> deleteRoom({String? password}) async {
    final res = await _deleteRoom(
      DeleteRoomParams(slug: state.room!.slug, password: password),
    );
    return res.fold((f) => f.message, (_) {
      emit(state.copyWith(phase: WatchPhase.deleted));
      return null;
    });
  }

  /// Moves the room to another of the user's groups. Returns null on success
  /// (and updates [WatchState.room]'s group), or a translation key on failure.
  /// Takes everyone in this room to the room [targetSlug] (same group). Needs
  /// the "take everyone" privilege. Null on success, else a translation key.
  Future<String?> transferEveryone(String targetSlug) async {
    final slug = state.room?.slug;
    if (slug == null || slug.isEmpty) return TranslationKeys.errorUnknown;
    if (!state.can(RoomAction.transfer)) return TranslationKeys.roomNoPermission;
    try {
      await _extras.transferRoom(slug, targetSlug);
      return null;
    } catch (e) {
      return _extrasError(e);
    }
  }

  Future<String?> moveToGroup(int groupId) async {
    final room = state.room;
    if (room == null) return TranslationKeys.errorUnknown;
    final res = await sl<MoveRoomUseCase>()(
      MoveRoomParams(slug: room.slug, groupId: groupId),
    );
    if (isClosed) return null;
    return res.fold((f) => f.message, (_) {
      final current = state.room;
      if (current != null) {
        emit(state.copyWith(room: current.copyWith(groupId: groupId)));
      }
      return null;
    });
  }

  // ===========================================================================
  // Raise hand · host-only · ready check · resume · schedule · RSVP
  // ===========================================================================

  /// This client's socket id right now (changes on reconnect).
  String? get mySocketId => _repo.socketId;

  /// The presence entry for a socket id (name + avatar), or null.
  PresenceUser? presenceById(String socketId) {
    for (final u in state.presence) {
      if (u.id == socketId) return u;
    }
    return null;
  }

  /// Whether my hand is currently up (my socket id is in `hands`).
  bool get myHandUp {
    final id = _repo.socketId;
    return id != null && state.hands.any((h) => h.id == id);
  }

  void toggleHand() => _repo.raiseHand(!myHandUp);

  /// Someone else raised a hand: banner + a short alert sound and tap. Played
  /// here (once), not in the banner widget — the room and fullscreen stacks
  /// can both be mounted at the same time.
  void _onHandRaised(RaisedHand h) {
    if (h.id.isNotEmpty && h.id == _repo.socketId) return;
    if (!_handAlerts.isClosed) _handAlerts.add(h);
    // `alert` only sounds on desktop; phones ignore it, so add the system
    // click there (no extra audio package needed). Plus a light tap.
    SystemSound.play(SystemSoundType.alert);
    SystemSound.play(SystemSoundType.click);
    HapticFeedback.lightImpact();
  }

  void _onRoomHost(RoomHostInfo info) {
    final room = state.room;
    emit(
      state.copyWith(
        hostUserIds: info.hostUserIds,
        room: room?.copyWith(hostOnly: info.hostOnly),
        permissions: info.permissions,
      ),
    );
    // A non-host can't act on a resume offer in a host-only room.
    if (!state.canControl && state.resumeOffer != null) {
      emit(state.copyWith(clearResumeOffer: true));
    }
  }

  void _onReadyCheck(ReadyCheck check) {
    _readyExpiry?.cancel();
    // Re-base `endsAt` on this device's clock: a phone whose clock is off from
    // the server's must still show a fresh check (it lasts at most 60 s).
    var left = check.endsAt.difference(DateTime.now());
    if (left <= Duration.zero || left > const Duration(seconds: 60)) {
      left = const Duration(seconds: 60);
    }
    final local = ReadyCheck(
      by: check.by,
      byName: check.byName,
      endsAt: DateTime.now().add(left),
      users: check.users,
    );
    emit(state.copyWith(readyCheck: local));
    _readyExpiry = Timer(left + const Duration(seconds: 2), () {
      if (!isClosed) emit(state.copyWith(clearReadyCheck: true));
    });
  }

  /// True when I started the running ready check.
  bool get isReadyStarter {
    final id = _repo.socketId;
    final check = state.readyCheck;
    return id != null && check != null && check.by == id;
  }

  /// My answer in the running ready check (null = not answered yet).
  bool? get myReadyAnswer {
    final id = _repo.socketId;
    final check = state.readyCheck;
    if (id == null || check == null) return null;
    for (final u in check.users) {
      if (u.id == id) return u.ready;
    }
    return null;
  }

  void startReadyCheck() {
    if (_blocked()) return;
    _repo.readyStart();
  }

  void answerReady(bool ready) => _repo.readyAnswer(ready);
  void forceReadyStart() => _repo.readyForce();
  void cancelReadyCheck() => _repo.readyCancel();

  void _onResumeOffer(double position) {
    final room = state.room;
    if (room == null || room.isTv || room.isExternal) return;
    if (!state.canControl) return;
    emit(state.copyWith(resumeOffer: position));
  }

  void dismissResume() => emit(state.copyWith(clearResumeOffer: true));

  /// "Continue from …": seek the whole room forward to the saved position with
  /// the normal `control seek`. Playback then starts the usual way.
  Future<void> acceptResume() async {
    final position = state.resumeOffer;
    emit(state.copyWith(clearResumeOffer: true));
    if (position == null || _blocked()) return;
    final target = Duration(milliseconds: (position * 1000).round());
    if (_player != null && state.videoReady) {
      await seekTo(target);
      return;
    }
    // Player not open yet: tell the room now, and land there locally once the
    // media opens (the server doesn't echo a control back to its sender).
    _repo.sendControl(action: 'seek', currentTime: position);
    _pendingSync = PlaybackSync(
      isPlaying: false,
      currentTime: position,
      playbackRate: state.playbackRate,
      serverTime: DateTime.now().millisecondsSinceEpoch,
    );
  }

  RoomExtrasRemoteDataSource get _extras => sl<RoomExtrasRemoteDataSource>();

  /// Maps a failed room-extras request to a translation key.
  static String _extrasError(Object e) {
    if (e is ServerException) {
      switch (e.serverMessage) {
        case 'not_room_manager':
          return TranslationKeys.roomNotManager;
        case 'time_out_of_range':
        case 'invalid_time':
          return TranslationKeys.roomScheduleOutOfRange;
        case 'episode_is_current':
          return TranslationKeys.roomEpisodeIsCurrent;
        case 'episode_adding':
          return TranslationKeys.roomEpisodeBusy;
        case 'episode_exists':
          return TranslationKeys.roomEpisodeExists;
        case 'transfer_target_not_found':
          return TranslationKeys.roomTransferNotFound;
        case 'transfer_target_locked':
          return TranslationKeys.roomTransferLocked;
        case 'episodes_not_supported':
          return TranslationKeys.roomEpisodesNotSupported;
        case 'episode_link_unsupported':
          return TranslationKeys.roomEpisodeLinkUnsupported;
        case 'episode_not_found':
          return TranslationKeys.roomEpisodeNotFound;
        case 'room_has_no_video':
          return TranslationKeys.roomHasNoVideo;
        case 'title_required':
          return TranslationKeys.roomEpisodeTitleRequired;
        case 'host_only':
          return TranslationKeys.roomHostOnlyLocked;
        case 'no_permission':
          return TranslationKeys.roomNoPermission;
        case 'operation_canceled':
          return TranslationKeys.operationCanceled;
      }
      // 422 "Please choose a video file or paste a link." (plain text).
      if (e.statusCode == 422 && (e.serverMessage ?? '').contains(' ')) {
        return TranslationKeys.roomEpisodeNeedsSource;
      }
      return e.message;
    }
    return TranslationKeys.errorUnknown;
  }

  /// Room creator only: the members' privileges for the privileges sheet.
  /// Returns the data, or a translation key on failure.
  Future<({RoomPermissionsData? data, String? error})> loadPermissions() async {
    final slug = state.room?.slug;
    if (slug == null || slug.isEmpty) return (data: null, error: TranslationKeys.errorUnknown);
    try {
      return (data: await _extras.getPermissions(slug), error: null);
    } catch (e) {
      return (data: null, error: _extrasError(e));
    }
  }

  /// Room creator only: saves the privileges ("all members" + each member's
  /// set). The server then tells everyone (`room_host`). Null on success, else
  /// a translation key.
  Future<String?> savePermissions(RoomActionSet all, Map<int, RoomActionSet> users) async {
    final slug = state.room?.slug;
    if (slug == null || slug.isEmpty) return TranslationKeys.errorUnknown;
    try {
      await _extras.savePermissions(slug, all: all, users: users);
      return null;
    } catch (e) {
      return _extrasError(e);
    }
  }

  /// Room creator (host) only: set (or with null, clear) the room's scheduled watch time.
  /// Null on success, else a translation key.
  Future<String?> setSchedule(DateTime? startsAt) async {
    final room = state.room;
    if (room == null) return TranslationKeys.errorUnknown;
    try {
      final saved = await _extras.updateSettings(
        room.slug,
        startsAt: startsAt,
        clearStartsAt: startsAt == null,
      );
      if (isClosed) return null;
      final current = state.room;
      if (current != null) {
        emit(
          state.copyWith(
            room: current.copyWith(
              startsAt: saved.startsAt,
              clearStartsAt: saved.startsAt == null,
            ),
          ),
        );
      }
      if (saved.startsAt != null) loadRsvp();
      return null;
    } catch (e) {
      return _extrasError(e);
    }
  }

  /// Loads the "who's coming" list (best-effort; socket `rsvp` keeps it fresh).
  Future<void> loadRsvp() async {
    final slug = state.room?.slug;
    if (slug == null || slug.isEmpty) return;
    try {
      final items = await _extras.getRsvp(slug);
      if (!isClosed) emit(state.copyWith(rsvp: items));
    } catch (_) {
      /* keep the current list */
    }
  }

  /// My line in the answers: null when I neither answered nor was invited.
  RsvpItem? get myRsvp {
    final me = state.myUserId;
    if (me == null) return null;
    for (final i in state.rsvp) {
      if (i.userId == me) return i;
    }
    return null;
  }

  /// Answers; pressing the current answer again withdraws it. Null on success,
  /// else a translation key.
  Future<String?> answerRsvp(RsvpAnswer answer) =>
      _saveRsvp({'answer': myRsvp?.answer == answer ? null : answer.name});

  /// Saves the note next to my answer (empty clears it). Null on success, else
  /// a translation key.
  Future<String?> saveRsvpNote(String note) => _saveRsvp({'note': note});

  Future<String?> _saveRsvp(Map<String, String?> change) async {
    final slug = state.room?.slug;
    if (slug == null || slug.isEmpty) return TranslationKeys.errorUnknown;
    try {
      final items = await _extras.setRsvp(slug, change);
      if (!isClosed) emit(state.copyWith(rsvp: items));
      return null;
    } catch (e) {
      return _extrasError(e);
    }
  }

  // ===========================================================================
  // Series rooms (episodes)
  // ===========================================================================

  /// Transient messages (translation keys) for a snackbar — e.g. an episode
  /// added by link finished, or failed.
  final _notices = StreamController<String>.broadcast();
  Stream<String> get notices => _notices.stream;

  void _notice(String key) {
    if (!_notices.isClosed) _notices.add(key);
  }

  Timer? _episodeJobPoll;

  /// Upload / download / local rooms can be (or become) a series, even when
  /// the room object we opened with predates it.
  bool get _mayHaveEpisodes {
    final room = state.room;
    if (room == null) return false;
    if (room.isSeries) return true;
    final t = room.roomType;
    return t == RoomType.upload || t == RoomType.download || t == RoomType.local;
  }

  /// The episode-list request running now (shared by close calls), and whether
  /// another call came in while it ran.
  Future<void>? _episodesLoad;
  bool _episodesLoadAgain = false;

  /// Re-fetches the episode list (on entry, `episodes_changed`, after a switch).
  ///
  /// One switch arrives as several events at once (`source_changed`,
  /// `episode_changed`, `episodes_changed`), and each asked for the list.
  /// Calls that come close together now share one request; a call made while
  /// a request runs gets one more request after it, so the list is never older
  /// than the last change.
  Future<void> loadEpisodes() {
    final running = _episodesLoad;
    if (running != null) {
      _episodesLoadAgain = true;
      return running;
    }
    final load = _loadEpisodesNow();
    _episodesLoad = load;
    return load;
  }

  Future<void> _loadEpisodesNow() async {
    try {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      _episodesLoadAgain = false;
      final slug = state.room?.slug;
      if (isClosed || slug == null || slug.isEmpty) return;
      try {
        final list = await _extras.getEpisodes(slug);
        if (!isClosed) await _applyEpisodeList(list);
      } catch (_) {
        /* keep the current list */
      }
    } finally {
      _episodesLoad = null;
      if (_episodesLoadAgain && !isClosed) {
        _episodesLoadAgain = false;
        unawaited(loadEpisodes());
      }
    }
  }

  Future<void> _applyEpisodeList(EpisodeList list) async {
    final room = state.room;
    if (room == null) return;
    final current = list.currentEpisodeId;
    if (current != null && room.currentEpisodeId == null) {
      // The room became a series. If it still plays the file this device
      // knew, that file is now the current episode: keep this device's copy
      // under that episode's key. If it moved on meanwhile (e.g. switched
      // while we were away), load the episode it plays now instead.
      final res = await _getRoom(room.slug);
      if (isClosed) return;
      final fresh = res.fold((_) => null, (r) => r);
      if (fresh == null || fresh.currentEpisodeId != current) {
        emit(state.copyWith(episodes: list.items));
        return;
      }
      if (fresh.videoFilename == room.videoFilename) {
        await _cache.rekey(room.slug, CacheManager.episodeKey(room.slug, current));
        if (isClosed) return;
        final cur = state.room ?? room;
        emit(
          state.copyWith(
            episodes: list.items,
            room: cur.copyWith(currentEpisodeId: current, videoSize: fresh.videoSize),
          ),
        );
      } else {
        emit(state.copyWith(episodes: list.items));
        await _applyEpisode(
          EpisodeChange(
            episodeId: current,
            title: '',
            videoFilename: fresh.videoFilename,
            subtitleFilename: fresh.subtitleFilename,
            currentTime: fresh.lastPosition ?? 0,
          ),
        );
      }
      return;
    }
    emit(state.copyWith(episodes: list.items));
    if (current != null && room.currentEpisodeId != null && current != room.currentEpisodeId) {
      // A switch we missed (e.g. while disconnected): load it now.
      final res = await _getRoom(room.slug);
      if (isClosed) return;
      res.fold((_) {}, (r) {
        if (r.currentEpisodeId != current) return;
        _applyEpisode(
          EpisodeChange(
            episodeId: current,
            title: '',
            videoFilename: r.videoFilename,
            subtitleFilename: r.subtitleFilename,
            currentTime: r.lastPosition ?? 0,
          ),
        );
      });
    }
  }

  /// The room switched to another episode: load its file (from this device's
  /// copy of that episode if there is one), at the episode's position, paused.
  /// In a `local` room the viewer is asked for their own file again.
  Future<void> _applyEpisode(EpisodeChange c) async {
    final room = state.room;
    if (room == null || room.isExternal || room.isTv) return;
    final same =
        room.currentEpisodeId == c.episodeId && room.videoFilename == c.videoFilename;
    if (same) {
      // Already applied (source_changed came first): just refresh.
      loadEpisodes();
      return;
    }
    final at = c.currentTime;
    final subtitle = AppConfig.subtitleUrl(c.subtitleFilename);
    // A personal subtitle belongs to the old episode: back to the room's.
    final settings = _roomSubtitleSettings;
    _roomSubtitleUrl = null;
    _roomSubtitleSettings = null;
    _watchOnline = false;
    _resetReplay();
    emit(
      state.copyWith(
        room: room.copyWith(
          currentEpisodeId: c.episodeId,
          videoFilename: c.videoFilename,
          clearVideoFilename: c.videoFilename == null,
          subtitleFilename: c.subtitleFilename,
          lastPosition: at,
          clearVideoSize: true,
        ),
        videoReady: false,
        videoError: false,
        needsLocalFile: false,
        isPlaying: false,
        position: Duration(milliseconds: (at * 1000).round()),
        duration: Duration.zero,
        subtitleUrl: subtitle,
        clearSubtitleUrl: subtitle == null,
        personalSubtitle: false,
        subtitleSettings: settings,
        clearResumeOffer: true,
      ),
    );
    // Land paused at the episode's position once the new media opens.
    _pendingSync = PlaybackSync(
      isPlaying: false,
      currentTime: at,
      playbackRate: 1,
      serverTime: DateTime.now().millisecondsSinceEpoch,
    );
    try {
      await _player?.pause();
    } catch (_) {/* player already gone */}
    if (isClosed) return;
    _startVideoSource();
    loadEpisodes();
    _refreshVideoSize();
  }

  /// `videoSize` belongs to the current episode — re-read it after a switch.
  Future<void> _refreshVideoSize() async {
    final slug = state.room?.slug;
    if (slug == null) return;
    final res = await _getRoom(slug);
    if (isClosed) return;
    res.fold((_) {}, (r) {
      final cur = state.room;
      if (cur == null || cur.currentEpisodeId != r.currentEpisodeId) return;
      emit(state.copyWith(room: cur.copyWith(videoSize: r.videoSize)));
    });
  }

  /// Switches the whole room to [e]. Anyone may, except in a host-only room
  /// (hosts only). Null on success, else a translation key.
  Future<String?> playEpisode(Episode e) async {
    final slug = state.room?.slug;
    if (slug == null) return TranslationKeys.errorUnknown;
    if (_blocked()) return null;
    try {
      final list = await _extras.playEpisode(slug, e.id);
      if (!isClosed) await _applyEpisodeList(list);
      return null;
    } catch (err) {
      return _extrasError(err);
    }
  }

  Future<String?> playNextEpisode() async {
    final next = state.nextEpisode;
    return next == null ? null : playEpisode(next);
  }

  Future<String?> playPreviousEpisode() async {
    final prev = state.previousEpisode;
    return prev == null ? null : playEpisode(prev);
  }

  /// Room creator (host): rename an episode. Null on success, else a translation key.
  Future<String?> renameEpisode(int id, String title) async {
    final slug = state.room?.slug;
    if (slug == null) return TranslationKeys.errorUnknown;
    try {
      final list = await _extras.updateEpisode(slug, id, title: title.trim());
      if (!isClosed) await _applyEpisodeList(list);
      return null;
    } catch (e) {
      return _extrasError(e);
    }
  }

  /// Room creator (host): delete an episode (not the current one) and this device's copy
  /// of it. Null on success, else a translation key.
  Future<String?> deleteEpisode(int id) async {
    final slug = state.room?.slug;
    if (slug == null) return TranslationKeys.errorUnknown;
    try {
      final list = await _extras.deleteEpisode(slug, id);
      if (isClosed) return null;
      await _applyEpisodeList(list);
      await _cache.delete(CacheManager.episodeKey(slug, id));
      return null;
    } catch (e) {
      return _extrasError(e);
    }
  }

  /// Room creator (host): delete the room's video but keep the room. [episodeId]
  /// picks the episode of a series room. Viewers are updated by the server's
  /// socket events. Null on success, else a translation key.
  Future<String?> deleteVideo({int? episodeId}) async {
    final room = state.room;
    if (room == null || room.slug.isEmpty) return TranslationKeys.errorUnknown;
    try {
      await _extras.deleteVideo(room.slug, episodeId: episodeId);
      final key = episodeId != null
          ? CacheManager.episodeKey(room.slug, episodeId)
          : CacheManager.keyFor(room);
      await _cache.delete(key);
      return null;
    } catch (e) {
      return _extrasError(e);
    }
  }

  /// Room creator (host): upload a file from this device as a new episode. Shows in the
  /// operations panel (cancellable there) and as [WatchState.episodeTask].
  /// Null on success, else a translation key.
  Future<String?> addEpisodeFile(String path, {required String title, String? fileName}) async {
    final room = state.room;
    if (room == null) return TranslationKeys.errorUnknown;
    if (state.episodeTask != null) return TranslationKeys.roomEpisodeBusy;
    final ops = sl<OperationsCubit>();
    final opId = 'episode_${DateTime.now().microsecondsSinceEpoch}';
    final label = title.isEmpty ? room.name : '${room.name} · $title';
    final token = ops.beginUpload(opId, label);
    emit(state.copyWith(episodeTask: EpisodeTask(title: label, isLink: false, progress: 0)));
    try {
      final id = await _extras.addEpisodeFile(
        room.slug,
        filePath: path,
        title: title,
        cancelToken: token,
        onSendProgress: (sent, total) {
          ops.updateUpload(opId, sent, total);
          if (total > 0 && !isClosed && state.episodeTask != null) {
            emit(state.copyWith(episodeTask: EpisodeTask(title: label, isLink: false, progress: sent / total)));
          }
        },
      );
      ops.finishUpload(opId, slug: room.slug);
      // The uploader already has the file: keep it as this device's copy of
      // the new episode, so it plays from disk once switched to.
      if (id != null && room.roomType != RoomType.download) {
        unawaited(
          _cache.importLocalFile(
            CacheManager.episodeKey(room.slug, id),
            path,
            slug: room.slug,
            title: title.isEmpty ? room.name : '${room.name} · $title',
            originalName: fileName,
          ),
        );
      }
      if (isClosed) return null;
      emit(state.copyWith(clearEpisodeTask: true));
      await loadEpisodes();
      return null;
    } catch (e) {
      final key = _extrasError(e);
      ops.failUpload(opId, key);
      if (!isClosed) emit(state.copyWith(clearEpisodeTask: true));
      return key;
    }
  }

  /// Room creator (host): have the server download [url] as a new episode, then poll the
  /// job (it also shows in the operations panel). Null once started, else a
  /// translation key; the outcome arrives on [notices].
  Future<String?> addEpisodeLink(String url, {required String title}) async {
    final room = state.room;
    if (room == null) return TranslationKeys.errorUnknown;
    if (state.episodeTask != null) return TranslationKeys.roomEpisodeBusy;
    try {
      final jobId = await _extras.addEpisodeLink(room.slug, title: title, videoUrl: url.trim());
      if (isClosed) return null;
      final label = title.isEmpty ? room.name : '${room.name} · $title';
      emit(state.copyWith(episodeTask: EpisodeTask(title: label, isLink: true)));
      sl<OperationsCubit>().refresh();
      _pollEpisodeJob(jobId, label);
      return null;
    } catch (e) {
      return _extrasError(e);
    }
  }

  void _pollEpisodeJob(String jobId, String label) {
    _episodeJobPoll?.cancel();
    var failures = 0;
    var inFlight = false;
    _episodeJobPoll = Timer.periodic(const Duration(seconds: 1), (t) async {
      if (inFlight) return;
      inFlight = true;
      final res = await sl<DownloadProgressUseCase>()(jobId);
      inFlight = false;
      if (isClosed || !t.isActive) {
        t.cancel();
        return;
      }
      res.fold(
        (_) {
          // A few misses are transient; a job that stays gone has ended.
          if (++failures < 5) return;
          t.cancel();
          emit(state.copyWith(clearEpisodeTask: true));
          _notice(TranslationKeys.roomEpisodeAddFailed);
        },
        (DownloadProgress p) {
          failures = 0;
          if (p.isDone) {
            t.cancel();
            emit(state.copyWith(clearEpisodeTask: true));
            _notice(TranslationKeys.roomEpisodeAdded);
            loadEpisodes();
          } else if (p.isError) {
            t.cancel();
            emit(state.copyWith(clearEpisodeTask: true));
            _notice(TranslationKeys.roomEpisodeAddFailed);
          } else if (state.episodeTask != null) {
            emit(
              state.copyWith(
                episodeTask: EpisodeTask(
                  title: label,
                  isLink: true,
                  progress: p.percent == null ? null : p.percent! / 100,
                ),
              ),
            );
          }
        },
      );
    });
  }

  // ===========================================================================
  // Replay — recorded chat + reactions fly over the video at their moment
  // ===========================================================================

  static const _replayPrefKey = 'room_replay_reactions';

  /// How far ahead of the playhead each fetch reaches (seconds).
  static const _replayWindow = 300.0;

  /// Most replayed items fired per tick, so a burst doesn't flood the screen.
  static const _replayPerTick = 6;

  Timer? _replayTimer;
  final List<ReplayEvent> _replayQueue = [];
  final Set<int> _replayFired = {};
  double _replayLastPos = -1;

  /// Fetched up to this video time; -1 = nothing fetched yet.
  double _replayFetchedTo = -1;

  bool _replayFetching = false;
  DateTime? _replayRetryAt;

  /// Bumped on every reset; a fetch from an older generation is discarded.
  int _replayGen = 0;

  /// Turns replay on/off (remembered on this device).
  void toggleReplay() {
    final on = !state.replayOn;
    _storage.setBool(_replayPrefKey, on);
    emit(state.copyWith(replayOn: on));
    if (on) {
      _startReplay();
    } else {
      _replayTimer?.cancel();
      _replayTimer = null;
      _resetReplay();
    }
  }

  void _startReplay() {
    _resetReplay();
    _replayTimer ??= Timer.periodic(const Duration(milliseconds: 400), (_) => _replayTick());
  }

  /// Forget everything fetched (seek, episode / source change); the next tick
  /// refetches from the playhead.
  void _resetReplay() {
    _replayGen++;
    _replayQueue.clear();
    _replayFired.clear();
    _replayLastPos = -1;
    _replayFetchedTo = -1;
    _replayFetching = false;
    _replayRetryAt = null;
  }

  /// The room's playback position (canonical seconds), or null when unknown.
  double? get _replayPosition {
    if (state.isLive) return null;
    if (state.isExternal) return state.lastSync?.effectiveTime();
    if (_player == null || !state.videoReady) return null;
    return _canonicalSeconds;
  }

  void _replayTick() {
    if (isClosed || !state.replayOn) return;
    final pos = _replayPosition;
    if (pos == null) return;
    final last = _replayLastPos;
    if (last < 0 || pos < last - 1 || pos - last > 3) {
      // First tick or a seek: start over from here, skipping what was jumped.
      _resetReplay();
      _replayLastPos = pos;
      _fetchReplay();
      return;
    }
    var fired = 0;
    while (_replayQueue.isNotEmpty && _replayQueue.first.videoTime <= pos && fired < _replayPerTick) {
      _fireReplay(_replayQueue.removeAt(0));
      fired++;
    }
    _replayLastPos = pos;
    if (_replayFetchedTo >= 0 && pos > _replayFetchedTo - 60) _fetchReplay();
  }

  Future<void> _fetchReplay() async {
    final slug = state.room?.slug;
    if (slug == null || _replayFetching) return;
    final retry = _replayRetryAt;
    if (retry != null && DateTime.now().isBefore(retry)) return;
    _replayFetching = true;
    final gen = _replayGen;
    // Each window starts where the previous one ended (or at the playhead),
    // never at an older item — events recorded live since then must not come
    // back as a burst.
    final windowFrom = _replayFetchedTo >= 0 ? _replayFetchedTo : _replayLastPos;
    final to = windowFrom + _replayWindow;
    var from = windowFrom;
    int? afterId;
    try {
      // Pages of 500 inside this window, strictly after the last item (time,
      // id). Capped, and stops if a page doesn't move the cursor.
      for (var page = 0; page < 20; page++) {
        final items = await _extras.getEvents(slug, from: from, to: to, afterId: afterId);
        if (isClosed || gen != _replayGen) return;
        final queued = {for (final q in _replayQueue) q.id};
        final floor = _replayLastPos - 2;
        for (final e in items) {
          if (e.videoTime < floor) continue; // already behind the playhead
          if (_replayFired.contains(e.id) || queued.contains(e.id)) continue;
          _replayQueue.add(e);
        }
        if (items.length < 500) break;
        final last = items.last;
        if (last.id == afterId) break;
        from = last.videoTime;
        afterId = last.id;
      }
      _replayQueue.sort((a, b) => a.videoTime.compareTo(b.videoTime));
      _replayFetchedTo = to;
    } catch (_) {
      if (gen == _replayGen) _replayRetryAt = DateTime.now().add(const Duration(seconds: 15));
    } finally {
      if (gen == _replayGen) _replayFetching = false;
    }
  }

  void _fireReplay(ReplayEvent e) {
    if (!_replayFired.add(e.id)) return;
    if (e.isChat) {
      final m = ChatMessage(
        id: 'replay-${e.id}',
        name: e.name,
        text: e.body,
        ts: DateTime.now().millisecondsSinceEpoch,
        replay: true,
      );
      if (!_incomingChat.isClosed) _incomingChat.add(m);
    } else if (!_reactions.isClosed) {
      _reactions.add(ReactionEvent(emoji: e.body, id: 'replay-${e.id}', name: e.name, replay: true));
    }
  }

  // ===========================================================================
  // Bookmarks — local-only, per-room, persisted via KeyValueStorage
  // ===========================================================================

  List<Bookmark> loadBookmarks() {
    final slug = state.room?.slug;
    if (slug == null || slug.isEmpty) return [];
    if (_cachedBookmarks != null && _cachedBookmarkSlug == slug) {
      return _cachedBookmarks!;
    }
    final raw = _storage.getString(StorageKeys.bookmarks(slug));
    if (raw == null || raw.isEmpty) {
      // The same list is cached and returned: a caller that adds to it (the
      // first save) must not leave the cache empty.
      _cachedBookmarks = [];
      _cachedBookmarkSlug = slug;
      return _cachedBookmarks!;
    }
    try {
      final list = jsonDecode(raw) as List;
      _cachedBookmarks = list
          .map((e) => Bookmark.fromJson(e as Map<String, dynamic>))
          .toList();
      _cachedBookmarkSlug = slug;
      return _cachedBookmarks!;
    } catch (_) {
      _cachedBookmarks = [];
      _cachedBookmarkSlug = slug;
      return _cachedBookmarks!;
    }
  }

  /// The bookmarks of the video now playing. In a room with several videos
  /// each video has its own; ones saved before that (no video id) stay
  /// visible everywhere.
  List<Bookmark> currentBookmarks() {
    final all = loadBookmarks();
    final episodeId = state.room?.currentEpisodeId;
    if (episodeId == null) return all;
    return all.where((b) => b.episodeId == null || b.episodeId == episodeId).toList();
  }

  Future<void> saveBookmark({String? name}) async {
    final slug = state.room?.slug;
    if (slug == null || slug.isEmpty) return;
    _cachedBookmarks = null;
    final bookmarks = loadBookmarks();
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    bookmarks.insert(
      0,
      Bookmark(id: id, position: state.position, name: name, episodeId: state.room?.currentEpisodeId),
    );
    final encoded = jsonEncode(bookmarks.map((b) => b.toJson()).toList());
    await _storage.setString(StorageKeys.bookmarks(slug), encoded);
    if (isClosed) return;
    emit(state.copyWith(bookmarkVersion: state.bookmarkVersion + 1));
  }

  Future<void> deleteBookmark(String id) async {
    final slug = state.room?.slug;
    if (slug == null || slug.isEmpty) return;
    _cachedBookmarks = null;
    final bookmarks = loadBookmarks();
    bookmarks.removeWhere((b) => b.id == id);
    final encoded = jsonEncode(bookmarks.map((b) => b.toJson()).toList());
    await _storage.setString(StorageKeys.bookmarks(slug), encoded);
    if (isClosed) return;
    emit(state.copyWith(bookmarkVersion: state.bookmarkVersion + 1));
  }

  Future<void> updateBookmark(String id, {String? name}) async {
    final slug = state.room?.slug;
    if (slug == null || slug.isEmpty) return;
    _cachedBookmarks = null;
    final bookmarks = loadBookmarks();
    final idx = bookmarks.indexWhere((b) => b.id == id);
    if (idx == -1) return;
    // Rebuild rather than copyWith: copyWith treats a null `name` as "keep
    // existing", so it can't clear a name once set — a blank rename must stick.
    final current = bookmarks[idx];
    bookmarks[idx] = Bookmark(
      id: current.id,
      position: current.position,
      name: name,
      episodeId: current.episodeId,
    );
    final encoded = jsonEncode(bookmarks.map((b) => b.toJson()).toList());
    await _storage.setString(StorageKeys.bookmarks(slug), encoded);
    if (isClosed) return;
    emit(state.copyWith(bookmarkVersion: state.bookmarkVersion + 1));
  }

  // ===========================================================================
  // Teardown
  // ===========================================================================

  @override
  Future<void> close() async {
    _autoNext.dispose();
    await _autoNextSub.cancel();
    _bufferDebounce?.cancel();
    _torrentStallTimer?.cancel();
    _selfTypingIdle?.cancel();
    _readyExpiry?.cancel();
    _episodeJobPoll?.cancel();
    _replayTimer?.cancel();
    for (final t in _sendTimers.values) {
      t.cancel();
    }
    _sendTimers.clear();
    for (final t in _typingTimers.values) {
      t.cancel();
    }
    _typingTimers.clear();
    for (final s in _subs) {
      await s.cancel();
    }
    for (final s in _playerSubs) {
      await s.cancel();
    }
    await _player?.dispose();
    // Stop any vibration still mid-pattern, so leaving a room can't leave the
    // phone buzzing after the reactions are gone.
    _haptics.cancelPending();
    _repo.leave();
    await _reactions.close();
    await _draw.close();
    await _incomingChat.close();
    await _presenceNotices.close();
    await _chatFocus.close();
    await _handAlerts.close();
    await _controlDenied.close();
    await _readyDone.close();
    await _notices.close();
    return super.close();
  }
}
