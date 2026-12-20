import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart' as session;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_pcm_sound/flutter_pcm_sound.dart' as pcm;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '/core/services/foreground_service_controller.dart';
import '/injections/injection.dart';
import '/logic/identity/identity_cubit.dart';
import '/logic/storage/key_value_storage.dart';
import '/logic/storage/shared_prefs_storage.dart';
import '../../../data/datasources/watch_socket_datasource.dart';
import '../../../domain/entities/presence_user.dart';
import '../../../domain/repositories/watch_repository.dart';
import 'live_audio.dart';
import 'voice_state.dart';

/// Room voice over the socket.
///
/// **Live talk (sent by the mic button).** While the mic is open the recorder
/// streams raw PCM (16-bit LE, mono, 16 kHz); it is re-chunked into 40 ms
/// frames and sent as `live_start` → `live_frame`… → `live_end`, so the others
/// hear you as you speak, like a call. A silence gate stops sending frames
/// during pauses (mic stays open). Incoming frames go into a per-speaker
/// jitter buffer and are mixed into one low-latency PCM stream.
///
/// **Old push-to-talk clips (receive only).** Older app builds and old web
/// clients still send `voice_start`/`voice_chunk`/`voice_end` clips; those are
/// still reassembled and played as before. The mic no longer sends them.
class VoiceCubit extends Cubit<VoiceState> {
  VoiceCubit(this._repo, this._identity) : super(const VoiceState()) {
    _sub = _repo.voice.listen(_onVoice);
    _liveSub = _repo.live.listen(_onLive);
    _presenceSub = _repo.presence.listen(_onPresence);
    _connSub = _repo.connected.listen(_onConnected);
    _mixer.gain = voiceVolume;
  }

  /// Voice-call volume on this device (0..2; 1 = as sent).
  double get voiceVolume =>
      (double.tryParse(sl<KeyValueStorage>().getString(StorageKeys.voiceVolume) ?? '') ?? 1.0).clamp(0.0, 2.0);

  void setVoiceVolume(double v) {
    final g = v.clamp(0.0, 2.0);
    sl<KeyValueStorage>().setString(StorageKeys.voiceVolume, '$g');
    _mixer.gain = g;
    for (final p in _players.values) {
      p.setVolume(g.clamp(0.0, 1.0)).catchError((_) {});
    }
  }

  final WatchRepository _repo;
  final IdentityCubit _identity;
  final AudioRecorder _recorder = AudioRecorder();

  /// Local id under which we list *ourselves* in [VoiceState.speakers] while
  /// transmitting, so the speaker also sees their own "speaking" label — not
  /// only the listeners do. Never collides with a real socket id.
  static const _meId = 'me';

  StreamSubscription<VoiceEvent>? _sub;
  StreamSubscription<LiveEvent>? _liveSub;
  StreamSubscription<List<PresenceUser>>? _presenceSub;
  StreamSubscription<bool>? _connSub;

  /// Who is talking, per source; [VoiceState.speakers] is their union.
  final Map<String, String> _clipSpeakers = {};
  final Map<String, String> _liveSpeakers = {};
  String? _meName;

  /// socketId → display name from presence (names frames of a missed start).
  final Map<String, String> _presenceNames = {};

  // ---- old clips (receive only) ------------------------------------------

  /// Reassembling buffers + players keyed by speaker socket id.
  final Map<String, List<int>> _incoming = {};
  final Map<String, AudioPlayer> _players = {};

  // ---- live talk: transmit -----------------------------------------------

  /// `start()` (permission + recorder init) is async; track it so a stop
  /// that arrives mid-startup isn't dropped.
  bool _startingMic = false;
  bool _stopRequested = false;
  StreamSubscription<Uint8List>? _micSub;
  final LiveFrameChunker _chunker = LiveFrameChunker();
  final SilenceGate _gate = SilenceGate();

  // ---- live talk: receive / playback -------------------------------------

  final LiveMixer _mixer = LiveMixer();

  /// flutter_pcm_sound ships Android/iOS/macOS only. Elsewhere (Windows,
  /// Linux, web) live audio is not played; talkers are still shown.
  static bool get _playbackSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  Future<bool>? _playerInit;
  bool _pumping = false;
  DateTime _lastFeedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Feed callback fires when the native queue drops to this many samples
  /// (100 ms); each callback tops it up by one 40 ms frame (two when drained).
  /// 60 ms was too tight: a late callback on a busy phone emptied the native
  /// queue and the voice broke up.
  static const _feedThreshold = 1600;

  // ---- transmit ----------------------------------------------------------

  Future<void> startTalking() async {
    if (state.micActive || _startingMic) return;
    _startingMic = true;
    _stopRequested = false;
    try {
      if (!await _recorder.hasPermission()) {
        emit(state.copyWith(permissionDenied: true));
        return;
      }
      // iOS: the player's setup rewrites the audio session category, so it
      // must run before the recorder configures the session — never while
      // the mic is open.
      await _ensurePlayer();

      final stream = await _recorder.startStream(
        // Full-duplex: keep playback alive while the mic is hot so you hear
        // others (and the video) *while* talking. Echo cancellation + the
        // voice-communication audio path stop the speaker output from
        // feeding back into the mic.
        //   - iOS: mixWithOthers mixes the playAndRecord session with other
        //     audio rather than silencing it; defaultToSpeaker keeps it on
        //     the loudspeaker.
        //   - Android: voiceCommunication source + modeInCommunication put
        //     the device in VoIP mode (built-in AEC, simultaneous mic +
        //     speaker); speakerphone keeps audio on the loudspeaker.
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: kLiveSampleRate,
          numChannels: 1,
          echoCancel: true,
          noiseSuppress: true,
          autoGain: true,
          androidConfig: AndroidRecordConfig(
            audioSource: AndroidAudioSource.voiceCommunication,
            audioManagerMode: AudioManagerMode.modeInCommunication,
            speakerphone: true,
          ),
          iosConfig: IosRecordConfig(
            categoryOptions: [
              IosAudioCategoryOption.mixWithOthers,
              IosAudioCategoryOption.defaultToSpeaker,
              IosAudioCategoryOption.allowBluetooth,
              IosAudioCategoryOption.allowBluetoothA2DP,
            ],
          ),
        ),
      );
      _chunker.reset();
      _gate.reset();
      _repo.liveStart();
      _micSub = stream.listen(_onMicChunk, onError: (_) => stopTalking());
      emit(state.copyWith(micActive: true, permissionDenied: false));
      // The mic may have just been allowed: let the room's foreground service
      // add "microphone" now, while the app is in front, so the mic keeps
      // working with the screen locked.
      if (sl.isRegistered<ForegroundServiceController>()) sl<ForegroundServiceController>().refresh();
      // Show ourselves in the speaking indicator too (listeners already see us).
      _meName = _identity.state.trim();
      _syncSpeakers();
      HapticFeedback.vibrate(); // short buzz — you're live, start talking
    } catch (_) {
      await _micSub?.cancel();
      _micSub = null;
      emit(state.copyWith(micActive: false));
    } finally {
      _startingMic = false;
      // Turned off while we were still starting up → stop now.
      if (_stopRequested) await stopTalking();
    }
  }

  void _onMicChunk(Uint8List chunk) {
    for (final frame in _chunker.add(chunk)) {
      for (final f in _gate.filter(frame)) {
        _repo.liveFrame(f);
      }
    }
  }

  Future<void> stopTalking() async {
    // Stop arrived before startup finished — defer to startTalking's finally.
    if (_startingMic) {
      _stopRequested = true;
      return;
    }
    if (!state.micActive) return;
    _repo.liveEnd();
    emit(state.copyWith(micActive: false));
    _meName = null;
    _syncSpeakers();
    final sub = _micSub;
    _micSub = null;
    await sub?.cancel();
    try {
      await _recorder.stop();
    } catch (_) {}
    _chunker.reset();
  }

  // ---- live talk: receive ------------------------------------------------

  void _onLive(LiveEvent e) {
    switch (e.phase) {
      case LivePhase.start:
        if (e.id == _repo.socketId) return;
        _liveSpeakers[e.id] = _nameFor(e.id, e.name);
        _mixer.ensure(e.id);
        _syncSpeakers();
        unawaited(_kick());
      case LivePhase.frame:
        if (e.id == _repo.socketId) return;
        if (!_liveSpeakers.containsKey(e.id)) {
          // Missed `live_start` (e.g. joined mid-talk on an older server).
          _liveSpeakers[e.id] = _nameFor(e.id, null);
          _syncSpeakers();
        }
        _mixer.push(e.id, pcmFromBytes(e.data!));
        unawaited(_kick());
      case LivePhase.end:
        _mixer.remove(e.id);
        if (_liveSpeakers.remove(e.id) != null) _syncSpeakers();
      case LivePhase.talkers:
        // Sent right after our join completed: the full set of open mics.
        // Socket ids change on reconnect, so replace (not merge).
        final me = _repo.socketId;
        final items = Map<String, String>.from(e.talkers ?? const {})..remove(me);
        _liveSpeakers
          ..clear()
          ..addAll({for (final t in items.entries) t.key: _nameFor(t.key, t.value)});
        _mixer.retain(items.keys.toSet());
        for (final id in items.keys) {
          _mixer.ensure(id);
        }
        _syncSpeakers();
        if (items.isNotEmpty) unawaited(_kick());
        // Our mic is still open after a reconnect/rejoin → announce it again
        // (the server only accepts `live_start` once the join finished).
        if (state.micActive) _repo.liveStart();
    }
  }

  void _onConnected(bool connected) {
    if (connected) return;
    // Remote talkers are tied to the old socket session; the next
    // `live_talkers` (after re-join) re-lists whoever is still talking.
    _mixer.clear();
    if (_liveSpeakers.isNotEmpty) {
      _liveSpeakers.clear();
      _syncSpeakers();
    }
  }

  void _onPresence(List<PresenceUser> users) {
    _presenceNames
      ..clear()
      ..addAll({for (final u in users) u.id: u.name});
  }

  String _nameFor(String id, String? name) {
    if (name != null && name.trim().isNotEmpty) return name;
    return _presenceNames[id] ?? 'Anonymous';
  }

  // ---- live talk: playback -----------------------------------------------

  Future<bool> _ensurePlayer() => _playerInit ??= _initPlayer();

  Future<bool> _initPlayer() async {
    if (!_playbackSupported) return false;
    try {
      await pcm.FlutterPcmSound.setLogLevel(pcm.LogLevel.none);
      pcm.FlutterPcmSound.setFeedCallback(_onFeed);
      await pcm.FlutterPcmSound.setup(
        sampleRate: kLiveSampleRate,
        channelCount: 1,
        iosAudioCategory: pcm.IosAudioCategory.playAndRecord,
      );
      if (Platform.isIOS) {
        // setup() set playAndRecord with no options (earpiece, ducks the
        // video); restore the same options the recorder uses.
        await session.AVAudioSession().setCategory(
          session.AVAudioSessionCategory.playAndRecord,
          session.AVAudioSessionCategoryOptions.mixWithOthers |
              session.AVAudioSessionCategoryOptions.defaultToSpeaker |
              session.AVAudioSessionCategoryOptions.allowBluetooth |
              session.AVAudioSessionCategoryOptions.allowBluetoothA2dp,
        );
      }
      await pcm.FlutterPcmSound.setFeedThreshold(_feedThreshold);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Starts the playback pump if it isn't running and there is a speaker.
  /// Pumping is driven by the device clock (the feed callback), not a timer.
  Future<void> _kick() async {
    if (_mixer.isEmpty || isClosed) return;
    // Watchdog: a running pump always feeds every ~40 ms; if it went quiet,
    // the native side stopped calling back — restart it.
    if (_pumping && DateTime.now().difference(_lastFeedAt).inMilliseconds < 500) return;
    if (!await _ensurePlayer() || isClosed) return;
    if (_pumping && DateTime.now().difference(_lastFeedAt).inMilliseconds < 500) return;
    _pumping = true;
    _feed(2);
  }

  void _onFeed(int remainingFrames) {
    if (isClosed) return;
    if (_mixer.isEmpty) {
      // Nobody is talking any more: let the queue drain and go idle.
      _pumping = false;
      return;
    }
    _feed(remainingFrames < kLiveFrameSamples ? 2 : 1);
  }

  void _feed(int frames) {
    _lastFeedAt = DateTime.now();
    for (var i = 0; i < frames; i++) {
      final mixed = _mixer.mixFrame(); // silence while nobody is primed
      pcm.FlutterPcmSound.feed(pcm.PcmArrayInt16(bytes: mixed.buffer.asByteData())).catchError((_) {});
    }
  }

  // ---- old push-to-talk clips (receive only, unchanged) ------------------

  void _onVoice(VoiceEvent e) {
    switch (e.phase) {
      case VoicePhase.start:
        _incoming[e.id] = <int>[];
        _clipSpeakers[e.id] = e.name ?? 'Anonymous';
        _syncSpeakers();
      case VoicePhase.chunk:
        if (e.chunk != null) (_incoming[e.id] ??= <int>[]).addAll(e.chunk!);
      case VoicePhase.end:
        if (_clipSpeakers.remove(e.id) != null) _syncSpeakers();
        final bytes = _incoming.remove(e.id);
        if (bytes != null && bytes.isNotEmpty) _play(e.id, bytes);
    }
  }

  void _syncSpeakers() {
    if (isClosed) return;
    final next = <String, String>{..._clipSpeakers, ..._liveSpeakers};
    if (_meName != null) next[_meId] = _meName!;
    emit(state.copyWith(speakers: next));
  }

  Future<void> _play(String id, List<int> bytes) async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/rx_${id}_${DateTime.now().millisecondsSinceEpoch}.m4a');
      await file.writeAsBytes(bytes, flush: true);

      final player = _players.putIfAbsent(id, AudioPlayer.new);
      await player.setVolume(voiceVolume.clamp(0.0, 1.0));
      await player.setFilePath(file.path);
      await player.play();
    } catch (_) {
      /* unplayable clip (e.g. a web/webm peer) — ignore */
    }
  }

  @override
  Future<void> close() async {
    // Tell the room first (synchronously), before any await.
    if (state.micActive || _micSub != null) _repo.liveEnd();
    await _sub?.cancel();
    await _liveSub?.cancel();
    await _presenceSub?.cancel();
    await _connSub?.cancel();
    await _micSub?.cancel();
    _micSub = null;
    try {
      if (await _recorder.isRecording()) await _recorder.stop();
    } catch (_) {}
    await _recorder.dispose();
    for (final p in _players.values) {
      await p.dispose();
    }
    _mixer.clear();
    if (_playerInit != null && await _playerInit!) {
      pcm.FlutterPcmSound.setFeedCallback(null);
      try {
        await pcm.FlutterPcmSound.release();
      } catch (_) {}
    }
    return super.close();
  }
}
