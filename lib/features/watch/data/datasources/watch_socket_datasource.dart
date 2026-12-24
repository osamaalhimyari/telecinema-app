import 'dart:async';
import 'dart:typed_data';

import '/core/auth/auth_session.dart';
import '/core/config/app_config.dart';
import '/logic/identity/identity_cubit.dart';
import '/logic/socket/socket_cubit.dart';
import '../../domain/entities/chat_message.dart';
import '../../domain/entities/draw_event.dart';
import '../../domain/entities/playback_sync.dart';
import '../../domain/entities/presence_user.dart';
import '../../domain/entities/reaction_event.dart';
import '../../domain/entities/room_extras.dart';
import '../../domain/entities/source_change.dart';
import '../../domain/entities/subtitle_settings.dart';
import '../../domain/entities/typing_event.dart';
import 'media_socket.dart';

/// Binds the shared [SocketCubit] to a single room's realtime protocol — the
/// exact event set the website uses (`join_room`, `sync`, `control`, `chat`,
/// `room_users`, `wait_state`, `reaction`, `voice_*`, …). Owning the wiring
/// here keeps one live socket per signed-in user; the cubit just consumes the
/// typed streams below.
class WatchSocketDataSource {
  WatchSocketDataSource(this._socket, this._identity);

  final SocketCubit _socket;
  final IdentityCubit _identity;

  String? _slug;

  // ---- inbound streams ---------------------------------------------------
  final _sync = StreamController<PlaybackSync>.broadcast();
  final _chatHistory = StreamController<List<ChatMessage>>.broadcast();
  final _chat = StreamController<ChatMessage>.broadcast();
  final _chatThrottled = StreamController<String?>.broadcast();
  final _viewerCount = StreamController<int>.broadcast();
  final _presence = StreamController<List<PresenceUser>>.broadcast();
  final _waitState = StreamController<List<PresenceUser>>.broadcast();
  final _sourceChanged = StreamController<SourceChange>.broadcast();
  final _subtitleChanged = StreamController<String>.broadcast();
  final _subtitleSettings = StreamController<SubtitleSettings>.broadcast();
  final _forceResync = StreamController<PlaybackSync>.broadcast();
  final _reaction = StreamController<ReactionEvent>.broadcast();
  final _draw = StreamController<DrawEvent>.broadcast();
  final _typing = StreamController<TypingEvent>.broadcast();
  final _roomDeleted = StreamController<void>.broadcast();
  final _roomVideoReady = StreamController<void>.broadcast();
  final _roomMoved = StreamController<int>.broadcast();
  final _roomTransfer = StreamController<({String slug, String name})>.broadcast();
  final _accessRevoked = StreamController<void>.broadcast();
  final _voice = StreamController<VoiceEvent>.broadcast();
  final _live = StreamController<LiveEvent>.broadcast();
  final _camera = StreamController<CameraEvent>.broadcast();
  final _hands = StreamController<List<RaisedHand>>.broadcast();
  final _handRaised = StreamController<RaisedHand>.broadcast();
  final _roomHost = StreamController<RoomHostInfo>.broadcast();
  final _controlDenied = StreamController<String>.broadcast();
  final _readyCheck = StreamController<ReadyCheck>.broadcast();
  final _readyDone = StreamController<bool>.broadcast();
  final _resumeOffer = StreamController<double>.broadcast();
  final _rsvp = StreamController<List<RsvpItem>>.broadcast();
  final _episodeChanged = StreamController<EpisodeChange>.broadcast();
  final _episodesChanged = StreamController<void>.broadcast();

  Stream<PlaybackSync> get sync => _sync.stream;
  Stream<List<ChatMessage>> get chatHistory => _chatHistory.stream;
  Stream<ChatMessage> get chat => _chat.stream;

  /// Emits the `clientId` of a throttled send (null when unknown), so the
  /// matching optimistic message can be flagged as failed.
  Stream<String?> get chatThrottled => _chatThrottled.stream;

  /// Socket connectivity transitions (deduped). Lets the room flush its pending
  /// chat outbox the moment the connection comes back.
  Stream<bool> get connected => _socket.stream.map((s) => s.isConnected).distinct();
  Stream<int> get viewerCount => _viewerCount.stream;
  Stream<List<PresenceUser>> get presence => _presence.stream;
  Stream<List<PresenceUser>> get waitState => _waitState.stream;
  Stream<SourceChange> get sourceChanged => _sourceChanged.stream;
  Stream<String> get subtitleChanged => _subtitleChanged.stream;
  Stream<SubtitleSettings> get subtitleSettings => _subtitleSettings.stream;
  Stream<PlaybackSync> get forceResync => _forceResync.stream;
  Stream<ReactionEvent> get reaction => _reaction.stream;
  Stream<DrawEvent> get draw => _draw.stream;
  Stream<TypingEvent> get typing => _typing.stream;
  Stream<void> get roomDeleted => _roomDeleted.stream;

  /// The room got its (new) video: an empty room was filled, or a stream
  /// room's link was replaced. The page reloads the room.
  Stream<void> get roomVideoReady => _roomVideoReady.stream;

  /// Emits the new group id when the room is moved to another group
  /// (`room_moved`). Payloads naming a different slug are ignored.
  Stream<int> get roomMoved => _roomMoved.stream;

  /// Emits the room everyone here is taken to (`room_transfer`).
  Stream<({String slug, String name})> get roomTransfer => _roomTransfer.stream;

  /// Fires when this socket lost (or never had) access to the room — the
  /// server's `room_access_revoked` / `room_access_denied`.
  Stream<void> get accessRevoked => _accessRevoked.stream;
  Stream<VoiceEvent> get voice => _voice.stream;

  /// Live talk (real-time PCM): `live_start` / `live_frame` / `live_end` /
  /// `live_talkers` from the other viewers.
  Stream<LiveEvent> get live => _live.stream;

  /// Room cameras: `cam_list` / `cam_start` / `cam_end` / `cam_frame` /
  /// `cam_key` / `cam_full` / `cam_off`.
  Stream<CameraEvent> get camera => _camera.stream;

  /// This connection's id, to tell my own camera apart in `cam_list`.
  String? get mySocketId => _socket.rawSocket?.id;

  /// Everyone with a raised hand (`hands`), on every change and after join.
  Stream<List<RaisedHand>> get hands => _hands.stream;

  /// Someone else just raised a hand (`hand_raised`).
  Stream<RaisedHand> get handRaised => _handRaised.stream;

  /// Host-only mode + host user ids (`room_host`).
  Stream<RoomHostInfo> get roomHost => _roomHost.stream;

  /// The server refused one of our playback commands (`control_denied`).
  Stream<String> get controlDenied => _controlDenied.stream;
  Stream<ReadyCheck> get readyCheck => _readyCheck.stream;

  /// A ready check ended; true when it started playback.
  Stream<bool> get readyDone => _readyDone.stream;

  /// Saved position (seconds) offered to the first viewer of a fresh room.
  Stream<double> get resumeOffer => _resumeOffer.stream;
  Stream<List<RsvpItem>> get rsvp => _rsvp.stream;

  /// The series room switched episode (`episode_changed`).
  Stream<EpisodeChange> get episodeChanged => _episodeChanged.stream;

  /// The episode list changed (`episodes_changed`) — re-fetch it.
  Stream<void> get episodesChanged => _episodesChanged.stream;

  /// This client's current socket id (changes on reconnect), or null offline.
  String? get socketId => _socket.rawSocket?.id;

  final List<StreamSubscription<dynamic>> _subs = [];
  StreamSubscription<dynamic>? _statusSub;

  /// Joins [slug]: ensures the socket is up, announces the display name, binds
  /// every room event, and (re)emits `join_room` on each (re)connection.
  void join(String slug) {
    _slug = slug;
    _socket.connect(url: AppConfig.socketBaseUrl, auth: AuthSession.socketAuth);
    _bind();

    _statusSub ??= _socket.stream.listen((s) {
      if (s.isConnected) _announceAndJoin();
    });
    if (_socket.isConnected) _announceAndJoin();
  }

  void _announceAndJoin() {
    _identity.push();
    // `media: 1`: this app can send cameras and live voice through a media helper.
    _socket.emitEvent('join_room', {'roomSlug': _slug, 'media': 1});
  }

  void _bind() {
    if (_subs.isNotEmpty) return; // bind once; `on` is idempotent across reconnects
    _subs.addAll([
      _socket.on('sync').listen((d) => _emitSync(_sync, d)),
      _socket.on('rate_changed').listen((d) => _emitSync(_sync, d)),
      _socket.on('force_resync').listen((d) => _emitSync(_forceResync, d)),
      _socket.on('chat_history').listen(_onChatHistory),
      _socket.on('chat').listen(_onChat),
      _socket.on('chat_throttled').listen(_onChatThrottled),
      _socket.on('viewer_count').listen(_onViewerCount),
      _socket.on('room_users').listen((d) => _onUsers(_presence, d)),
      _socket.on('wait_state').listen((d) => _onUsers(_waitState, d)),
      _socket.on('source_changed').listen(_onSourceChanged),
      _socket.on('subtitle_changed').listen(_onSubtitleChanged),
      _socket.on('subtitle_settings_changed').listen(_onSubtitleSettings),
      _socket.on('reaction').listen(_onReaction),
      _socket.on('draw').listen(_onDraw),
      _socket.on('typing').listen(_onTyping),
      _socket.on('room_deleted').listen((_) => _add(_roomDeleted, null)),
      _socket.on('room_video_ready').listen((_) => _add(_roomVideoReady, null)),
      _socket.on('room_moved').listen(_onRoomMoved),
      _socket.on('room_transfer').listen(_onRoomTransfer),
      _socket.on('room_access_revoked').listen((_) => _add(_accessRevoked, null)),
      _socket.on('room_access_denied').listen((_) => _add(_accessRevoked, null)),
      _socket.on('voice_start').listen((d) => _onVoice(VoicePhase.start, d)),
      _socket.on('voice_chunk').listen((d) => _onVoice(VoicePhase.chunk, d)),
      _socket.on('voice_end').listen((d) => _onVoice(VoicePhase.end, d)),
      // Cameras and live voice: from this socket, or from a media helper
      // (see [_onMediaServer]); both end in [_onMediaEvent].
      for (final event in MediaSocket.events)
        _socket.on(event).listen((d) {
          // The server sends `live_talkers` when the join completed: it has
          // forgotten whether my camera or mic is on.
          if (event == 'live_talkers' && _mediaActive) _socket.emitEvent('media_state', {'active': true});
          if (_media == null) _onMediaEvent(event, d);
        }),
      _socket.on('media_server').listen(_onMediaServer),
      _socket.on('hands').listen((d) {
        if (d is Map) _add(_hands, RaisedHand.listFrom(d['users']));
      }),
      _socket.on('hand_raised').listen((d) {
        if (d is Map) _add(_handRaised, RaisedHand.fromJson(Map<String, dynamic>.from(d)));
      }),
      _socket.on('room_host').listen((d) {
        if (d is Map) _add(_roomHost, RoomHostInfo.fromJson(Map<String, dynamic>.from(d)));
      }),
      _socket.on('control_denied').listen(
        (d) => _add(_controlDenied, d is Map ? (d['reason']?.toString() ?? '') : ''),
      ),
      _socket.on('ready_check').listen((d) {
        if (d is Map) _add(_readyCheck, ReadyCheck.fromJson(Map<String, dynamic>.from(d)));
      }),
      _socket.on('ready_done').listen((d) => _add(_readyDone, d is Map && d['started'] == true)),
      _socket.on('resume_offer').listen((d) {
        final p = d is Map ? d['position'] : null;
        if (p is num && p > 0) _add(_resumeOffer, p.toDouble());
      }),
      _socket.on('rsvp').listen((d) => _add(_rsvp, RsvpItem.listFrom(d))),
      _socket.on('episode_changed').listen((d) {
        final c = d is Map ? EpisodeChange.fromJson(Map<String, dynamic>.from(d)) : null;
        if (c != null) _add(_episodeChanged, c);
      }),
      _socket.on('episodes_changed').listen((_) => _add(_episodesChanged, null)),
    ]);
  }

  // ---- outbound commands -------------------------------------------------

  void sendControl({required String action, double? currentTime, double? rate}) {
    _socket.emitEvent('control', {
      'action': action,
      'currentTime': ?currentTime,
      'rate': ?rate,
    });
  }

  void sendChat(String text, {String? clientId, String? audioUrl, int? durationMs, bool asMoby = false}) =>
      _socket.emitEvent('chat', {
        'text': text,
        'clientId': ?clientId,
        // Voice message: the uploaded clip filename + its length.
        'audioUrl': ?audioUrl,
        'durationMs': ?durationMs,
        // The assistant's answer: the server shows it as Moby's message.
        if (asMoby) 'bot': 'moby',
      });

  void sendReaction(String emoji) => _socket.emitEvent('reaction', {'emoji': emoji});

  /// Relays a drawing-stroke segment. [points] are normalized (0..1) pairs;
  /// [done] ends the stroke.
  void sendDraw({
    required String strokeId,
    required String color,
    required List<List<double>> points,
    required bool done,
  }) {
    _socket.emitEvent('draw', {
      'strokeId': strokeId,
      'color': color,
      'points': points,
      'done': done,
    });
  }

  void sendTyping(bool typing) => _socket.emitEvent('typing', {'typing': typing});

  void setBuffering(bool buffering) => _socket.emitEvent('buffer_state', {'buffering': buffering});

  void requestResync() => _socket.emitEvent('force_resync');

  void changeSource(String url) => _socket.emitEvent('change_source', {'url': url});

  /// Updates the room's shared subtitle settings. Only the provided fields are
  /// sent; the server clamps, persists and rebroadcasts them to everyone.
  void setSubtitleSettings({double? offset, int? weight, int? size}) {
    _socket.emitEvent('set_subtitle_settings', {
      'offset': ?offset,
      'weight': ?weight,
      'size': ?size,
    });
  }

  void voiceStart(String mimeType) => _socket.emitEvent('voice_start', {'mimeType': mimeType});
  void voiceChunk(List<int> bytes) => _socket.emitEvent('voice_chunk', bytes);
  void voiceEnd() => _socket.emitEvent('voice_end');

  // ---- cameras and live voice: where they go ----------------------------
  //
  // By default they travel on the main socket. When the server names a media
  // helper (`media_server` with a url and a ticket), they go to that helper
  // instead; `media_server` with no url means "use the main socket again".
  // The events and the ids are the same on both, so the cubits never know.

  MediaSocket? _media;
  String? _mediaUrl;
  int _mediaFails = 0;
  Timer? _mediaLostTimer;
  bool _micOn = false;
  bool _camOn = false;
  bool _camsEnabled = true;
  int _camsMax = 4;

  bool get _mediaActive => _micOn || _camOn;

  void _mediaEmit(String event, [dynamic data]) {
    final media = _media;
    if (media != null) {
      media.emit(event, data);
    } else if (_socket.isConnected) {
      _socket.emitEvent(event, data);
    }
  }

  void _setMediaActive({bool? mic, bool? cam}) {
    final before = _mediaActive;
    _micOn = mic ?? _micOn;
    _camOn = cam ?? _camOn;
    if (_mediaActive != before && _socket.isConnected) {
      _socket.emitEvent('media_state', {'active': _mediaActive});
    }
  }

  void _onMediaEvent(String event, dynamic d) {
    switch (event) {
      case 'live_start':
        _onLive(LivePhase.start, d);
      case 'live_frame':
        _onLive(LivePhase.frame, d);
      case 'live_end':
        _onLive(LivePhase.end, d);
      case 'live_talkers':
        _onLiveTalkers(d);
      case 'cam_list':
        if (d is Map) {
          _camsEnabled = d['enabled'] != false;
          if (d['max'] is num) _camsMax = (d['max'] as num).toInt();
        }
        _onCamList(d);
      case 'cam_start':
        if (d is Map) _add(_camera, CameraEvent(phase: CamPhase.start, camera: RemoteCamera.fromJson(d)));
      case 'cam_end':
        if (d is Map) _add(_camera, CameraEvent(phase: CamPhase.end, id: d['id']?.toString() ?? ''));
      case 'cam_frame':
        _onCamFrame(d);
      case 'cam_key':
        _add(_camera, const CameraEvent(phase: CamPhase.key));
      case 'cam_full':
        _add(_camera, const CameraEvent(phase: CamPhase.full));
      case 'cam_off':
        _add(_camera, const CameraEvent(phase: CamPhase.off));
    }
  }

  /// Nobody is announced on the path now in use: empty lists make the cubits
  /// drop the others' cameras and talk, and announce my own again.
  void _mediaPathIsEmpty() {
    _onLiveTalkers(const {'items': []});
    _onCamList({'enabled': _camsEnabled, 'max': _camsMax, 'items': const []});
  }

  void _closeMedia() {
    _mediaLostTimer?.cancel();
    _mediaLostTimer = null;
    _media?.close();
    _media = null;
  }

  void _onMediaServer(dynamic d) {
    final raw = d is Map ? d['url'] : null;
    final url = raw is String && raw.isNotEmpty ? raw : null;
    final ticket = d is Map ? d['ticket']?.toString() ?? '' : '';
    _closeMedia();
    if (url != _mediaUrl) _mediaFails = 0;
    _mediaUrl = url;
    if (url == null) {
      // Back on the main socket.
      _mediaPathIsEmpty();
      return;
    }
    // The helper is the path from now on (set before anything is announced,
    // so nothing more goes to the main socket).
    _media = MediaSocket(
      url: url,
      ticket: ticket,
      onEvent: _onMediaEvent,
      onConnected: () => _mediaFails = 0,
      onLost: () => _mediaLost(url),
    );
    // Until the helper sends its own lists, nobody is on this path.
    _mediaPathIsEmpty();
  }

  /// The helper at [url] dropped or refused: tell the main server (which
  /// answers with a fresh `media_server`), and again while nothing changes.
  void _mediaLost(String url) {
    if (_mediaUrl != url) return;
    _mediaPathIsEmpty();
    if (_mediaLostTimer != null) return;
    void report() {
      if (_mediaUrl != url || (_media?.isConnected ?? false)) {
        _mediaLostTimer = null;
        return;
      }
      _mediaFails++;
      if (_socket.isConnected) _socket.emitEvent('media_lost', {'url': url, 'hard': _mediaFails >= 3});
      _mediaLostTimer = Timer(const Duration(seconds: 4), report);
    }

    _mediaLostTimer = Timer(const Duration(seconds: 1), report);
  }

  // Live talk. Only sent while connected: socket_io_client buffers emits made
  // offline and would flush a burst of stale audio on reconnect (the server
  // rejects frames sent before `live_start` anyway). After a reconnect the
  // cubit re-sends `live_start` once the server's `live_talkers` confirms the
  // join completed.
  void liveStart() {
    _setMediaActive(mic: true);
    _mediaEmit('live_start');
  }

  /// One 1280-byte PCM16LE frame. Must be a real [Uint8List] so it travels as
  /// a binary attachment (a plain `List<int>` would be JSON-encoded).
  void liveFrame(Uint8List frame) => _mediaEmit('live_frame', frame);

  void liveEnd() {
    _mediaEmit('live_end');
    _setMediaActive(mic: false);
  }

  // Room cameras. Like live talk, only sent while connected (no stale burst
  // on reconnect); the cubit re-sends `cam_start` after `cam_list`.
  void camStart({required int width, required int height, required int rotation}) {
    _setMediaActive(cam: true);
    _mediaEmit('cam_start', {'width': width, 'height': height, 'rotation': rotation});
  }

  /// One H.264 piece; [data] must be a [Uint8List] to travel as binary.
  void camFrame(bool key, Uint8List data) => _mediaEmit('cam_frame', {'key': key, 'data': data});

  void camWatch(List<String> ids) => _mediaEmit('cam_watch', {'ids': ids});

  void camKey(String id) => _mediaEmit('cam_key', {'id': id});

  void camEnd() {
    _mediaEmit('cam_end');
    _setMediaActive(cam: false);
  }

  void raiseHand(bool up) => _socket.emitEvent('raise_hand', {'up': up});
  void readyStart() => _socket.emitEvent('ready_start');
  void readyAnswer(bool ready) => _socket.emitEvent('ready_answer', {'ready': ready});
  void readyForce() => _socket.emitEvent('ready_force');
  void readyCancel() => _socket.emitEvent('ready_cancel');

  /// Leave the room without tearing down the shared socket (decrements the
  /// server-side viewer count via the additive `leave_room` handler).
  void leave() {
    if (_slug != null) _socket.emitEvent('leave_room');
    _slug = null;
    _closeMedia();
    _mediaUrl = null;
    _micOn = false;
    _camOn = false;
  }

  // ---- inbound parsing ---------------------------------------------------

  void _emitSync(StreamController<PlaybackSync> c, dynamic d) {
    if (d is Map) _add(c, PlaybackSync.fromJson(Map<String, dynamic>.from(d)));
  }

  void _onChatHistory(dynamic d) {
    if (d is! Map) return;
    final msgs = d['messages'];
    if (msgs is! List) return;
    _add(
      _chatHistory,
      msgs
          .whereType<Map>()
          .map((m) => ChatMessage.fromJson(Map<String, dynamic>.from(m)))
          .toList(growable: false),
    );
  }

  void _onChat(dynamic d) {
    if (d is Map) _add(_chat, ChatMessage.fromJson(Map<String, dynamic>.from(d)));
  }

  void _onChatThrottled(dynamic d) {
    _add(_chatThrottled, d is Map ? d['clientId']?.toString() : null);
  }

  void _onViewerCount(dynamic d) {
    if (d is Map && d['count'] is num) _add(_viewerCount, (d['count'] as num).toInt());
  }

  void _onUsers(StreamController<List<PresenceUser>> c, dynamic d) {
    if (d is Map) _add(c, PresenceUser.listFrom(d['users']));
  }

  void _onSourceChanged(dynamic d) {
    if (d is Map) _add(_sourceChanged, SourceChange.fromJson(Map<String, dynamic>.from(d)));
  }

  /// Emits the new subtitle filename, or `''` when the room has none any more
  /// (an episode without a subtitle sends `filename: null`).
  void _onSubtitleChanged(dynamic d) {
    if (d is Map) _add(_subtitleChanged, d['filename']?.toString() ?? '');
  }

  void _onSubtitleSettings(dynamic d) {
    if (d is Map) _add(_subtitleSettings, SubtitleSettings.fromJson(Map<String, dynamic>.from(d)));
  }

  void _onReaction(dynamic d) {
    if (d is Map) _add(_reaction, ReactionEvent.fromJson(Map<String, dynamic>.from(d)));
  }

  void _onDraw(dynamic d) {
    if (d is Map) _add(_draw, DrawEvent.fromJson(Map<String, dynamic>.from(d)));
  }

  void _onTyping(dynamic d) {
    if (d is Map) _add(_typing, TypingEvent.fromJson(Map<String, dynamic>.from(d)));
  }

  void _onRoomTransfer(dynamic d) {
    if (d is! Map) return;
    final slug = d['slug']?.toString() ?? '';
    // A slug is letters, digits, dashes: anything else is not opened.
    if (slug == _slug || !RegExp(r'^[A-Za-z0-9_-]{1,120}$').hasMatch(slug)) return;
    _add(_roomTransfer, (slug: slug, name: d['name']?.toString() ?? ''));
  }

  void _onRoomMoved(dynamic d) {
    if (d is! Map) return;
    final slug = d['slug']?.toString();
    if (slug != null && slug.isNotEmpty && slug != _slug) return;
    final raw = d['groupId'];
    final groupId = raw is num ? raw.toInt() : int.tryParse('$raw');
    if (groupId != null) _add(_roomMoved, groupId);
  }

  void _onVoice(VoicePhase phase, dynamic d) {
    if (d is! Map) return;
    _add(
      _voice,
      VoiceEvent(
        phase: phase,
        id: d['id']?.toString() ?? '',
        name: d['name']?.toString(),
        mimeType: d['mimeType']?.toString(),
        chunk: phase == VoicePhase.chunk ? _bytesFrom(d['chunk']) : null,
      ),
    );
  }

  void _onLive(LivePhase phase, dynamic d) {
    if (d is! Map) return;
    final id = d['id']?.toString() ?? '';
    if (id.isEmpty) return;
    List<int>? data;
    if (phase == LivePhase.frame) {
      data = _bytesFrom(d['data']);
      if (data == null || data.isEmpty) return;
    }
    _add(_live, LiveEvent(phase: phase, id: id, name: d['name']?.toString(), data: data));
  }

  void _onLiveTalkers(dynamic d) {
    final raw = d is Map ? d['items'] : null;
    final items = <String, String>{};
    if (raw is List) {
      for (final it in raw.whereType<Map>()) {
        final id = it['id']?.toString() ?? '';
        if (id.isNotEmpty) items[id] = it['name']?.toString() ?? '';
      }
    }
    _add(_live, LiveEvent(phase: LivePhase.talkers, id: '', talkers: items));
  }

  void _onCamList(dynamic d) {
    if (d is! Map) return;
    final raw = d['items'];
    _add(
      _camera,
      CameraEvent(
        phase: CamPhase.list,
        enabled: d['enabled'] != false,
        max: d['max'] is num ? (d['max'] as num).toInt() : 4,
        cameras: [if (raw is List) for (final m in raw.whereType<Map>()) RemoteCamera.fromJson(m)],
      ),
    );
  }

  void _onCamFrame(dynamic d) {
    if (d is! Map) return;
    final id = d['id']?.toString() ?? '';
    final raw = d['data'];
    final data = raw is Uint8List ? raw : raw is ByteBuffer ? raw.asUint8List() : null;
    if (id.isEmpty || data == null || data.isEmpty) return;
    _add(_camera, CameraEvent(phase: CamPhase.frame, id: id, key: d['key'] == true, data: data));
  }

  List<int>? _bytesFrom(dynamic raw) {
    if (raw == null) return null;
    if (raw is Uint8List) return raw;
    if (raw is ByteBuffer) return raw.asUint8List();
    if (raw is List<int>) return raw;
    if (raw is List) return raw.whereType<num>().map((n) => n.toInt()).toList();
    return null;
  }

  void _add<T>(StreamController<T> c, T value) {
    if (!c.isClosed) c.add(value);
  }

  Future<void> dispose() async {
    leave();
    await _statusSub?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _sync.close();
    await _chatHistory.close();
    await _chat.close();
    await _chatThrottled.close();
    await _viewerCount.close();
    await _presence.close();
    await _waitState.close();
    await _sourceChanged.close();
    await _subtitleChanged.close();
    await _subtitleSettings.close();
    await _forceResync.close();
    await _reaction.close();
    await _draw.close();
    await _typing.close();
    await _roomDeleted.close();
    await _roomVideoReady.close();
    await _roomMoved.close();
    await _roomTransfer.close();
    await _accessRevoked.close();
    await _voice.close();
    await _live.close();
    await _camera.close();
    await _hands.close();
    await _handRaised.close();
    await _roomHost.close();
    await _controlDenied.close();
    await _readyCheck.close();
    await _readyDone.close();
    await _resumeOffer.close();
    await _rsvp.close();
    await _episodeChanged.close();
    await _episodesChanged.close();
  }
}

enum VoicePhase { start, chunk, end }

/// A relayed push-to-talk event from another viewer.
class VoiceEvent {
  const VoiceEvent({required this.phase, required this.id, this.name, this.mimeType, this.chunk});

  final VoicePhase phase;
  final String id;
  final String? name;
  final String? mimeType;
  final List<int>? chunk;
}

enum LivePhase { start, frame, end, talkers }

enum CamPhase { list, start, end, frame, key, full, off }

/// A camera that is on in the room.
class RemoteCamera {
  const RemoteCamera({required this.id, required this.name, required this.width, required this.height, required this.rotation});

  final String id;
  final String name;
  final int width;
  final int height;

  /// Clockwise degrees to turn the picture upright.
  final int rotation;

  factory RemoteCamera.fromJson(Map m) {
    int n(String k, int d) => m[k] is num ? (m[k] as num).toInt() : d;
    return RemoteCamera(
      id: m['id']?.toString() ?? '',
      name: m['name']?.toString() ?? '',
      width: n('width', 320),
      height: n('height', 240),
      rotation: n('rotation', 0),
    );
  }
}

/// A room-camera event. [CamPhase.list] comes after joining (cameras on,
/// whether cameras are allowed and how many); [CamPhase.key] asks my camera
/// for a key frame; [CamPhase.full] / [CamPhase.off] refuse my camera.
class CameraEvent {
  const CameraEvent({
    required this.phase,
    this.id = '',
    this.camera,
    this.cameras,
    this.enabled = true,
    this.max = 4,
    this.key = false,
    this.data,
  });

  final CamPhase phase;
  final String id;
  final RemoteCamera? camera;
  final List<RemoteCamera>? cameras;
  final bool enabled;
  final int max;
  final bool key;
  final Uint8List? data;
}

/// A live-talk event from the room. [data] is a PCM16LE mono 16 kHz frame
/// (for [LivePhase.frame]); [talkers] is socketId → name of the mics already
/// open (for [LivePhase.talkers], sent right after our join completes).
class LiveEvent {
  const LiveEvent({required this.phase, required this.id, this.name, this.data, this.talkers});

  final LivePhase phase;
  final String id;
  final String? name;
  final List<int>? data;
  final Map<String, String>? talkers;
}
