import 'dart:typed_data';

import '../../domain/entities/chat_message.dart';
import '../../domain/entities/draw_event.dart';
import '../../domain/entities/playback_sync.dart';
import '../../domain/entities/presence_user.dart';
import '../../domain/entities/reaction_event.dart';
import '../../domain/entities/room_extras.dart';
import '../../domain/entities/source_change.dart';
import '../../domain/entities/subtitle_settings.dart';
import '../../domain/entities/typing_event.dart';
import '../../domain/repositories/watch_repository.dart';
import '../datasources/watch_socket_datasource.dart';

class WatchRepositoryImpl implements WatchRepository {
  WatchRepositoryImpl(this._ds);

  final WatchSocketDataSource _ds;

  @override
  void join(String slug) => _ds.join(slug);
  @override
  void leave() => _ds.leave();

  @override
  Stream<PlaybackSync> get sync => _ds.sync;
  @override
  Stream<PlaybackSync> get forceResync => _ds.forceResync;
  @override
  Stream<List<ChatMessage>> get chatHistory => _ds.chatHistory;
  @override
  Stream<ChatMessage> get chat => _ds.chat;
  @override
  Stream<String?> get chatThrottled => _ds.chatThrottled;
  @override
  Stream<bool> get connected => _ds.connected;
  @override
  Stream<int> get viewerCount => _ds.viewerCount;
  @override
  Stream<List<PresenceUser>> get presence => _ds.presence;
  @override
  Stream<List<PresenceUser>> get waitState => _ds.waitState;
  @override
  Stream<SourceChange> get sourceChanged => _ds.sourceChanged;
  @override
  Stream<String> get subtitleChanged => _ds.subtitleChanged;
  @override
  Stream<SubtitleSettings> get subtitleSettings => _ds.subtitleSettings;
  @override
  Stream<ReactionEvent> get reaction => _ds.reaction;
  @override
  Stream<DrawEvent> get draw => _ds.draw;
  @override
  Stream<TypingEvent> get typing => _ds.typing;
  @override
  Stream<void> get roomDeleted => _ds.roomDeleted;

  @override
  Stream<void> get roomVideoReady => _ds.roomVideoReady;
  @override
  Stream<int> get roomMoved => _ds.roomMoved;

  @override
  Stream<({String slug, String name})> get roomTransfer => _ds.roomTransfer;
  @override
  Stream<void> get accessRevoked => _ds.accessRevoked;
  @override
  Stream<VoiceEvent> get voice => _ds.voice;
  @override
  Stream<LiveEvent> get live => _ds.live;
  @override
  Stream<CameraEvent> get camera => _ds.camera;
  @override
  String? get mySocketId => _ds.mySocketId;
  @override
  Stream<List<RaisedHand>> get hands => _ds.hands;
  @override
  Stream<RaisedHand> get handRaised => _ds.handRaised;
  @override
  Stream<RoomHostInfo> get roomHost => _ds.roomHost;
  @override
  Stream<String> get controlDenied => _ds.controlDenied;
  @override
  Stream<ReadyCheck> get readyCheck => _ds.readyCheck;
  @override
  Stream<bool> get readyDone => _ds.readyDone;
  @override
  Stream<double> get resumeOffer => _ds.resumeOffer;
  @override
  Stream<List<RsvpItem>> get rsvp => _ds.rsvp;
  @override
  Stream<EpisodeChange> get episodeChanged => _ds.episodeChanged;
  @override
  Stream<void> get episodesChanged => _ds.episodesChanged;
  @override
  String? get socketId => _ds.socketId;

  @override
  void sendControl({required String action, double? currentTime, double? rate}) =>
      _ds.sendControl(action: action, currentTime: currentTime, rate: rate);
  @override
  void sendChat(String text, {String? clientId, String? audioUrl, int? durationMs, bool asMoby = false}) =>
      _ds.sendChat(text, clientId: clientId, audioUrl: audioUrl, durationMs: durationMs, asMoby: asMoby);
  @override
  void sendReaction(String emoji) => _ds.sendReaction(emoji);
  @override
  void sendDraw({
    required String strokeId,
    required String color,
    required List<List<double>> points,
    required bool done,
  }) => _ds.sendDraw(strokeId: strokeId, color: color, points: points, done: done);
  @override
  void sendTyping(bool typing) => _ds.sendTyping(typing);
  @override
  void setBuffering(bool buffering) => _ds.setBuffering(buffering);
  @override
  void requestResync() => _ds.requestResync();
  @override
  void changeSource(String url) => _ds.changeSource(url);
  @override
  void setSubtitleSettings({double? offset, int? weight, int? size}) =>
      _ds.setSubtitleSettings(offset: offset, weight: weight, size: size);

  @override
  void voiceStart(String mimeType) => _ds.voiceStart(mimeType);
  @override
  void voiceChunk(List<int> bytes) => _ds.voiceChunk(bytes);
  @override
  void voiceEnd() => _ds.voiceEnd();

  @override
  void liveStart() => _ds.liveStart();
  @override
  void liveFrame(Uint8List frame) => _ds.liveFrame(frame);
  @override
  void liveEnd() => _ds.liveEnd();

  @override
  void camStart({required int width, required int height, required int rotation}) =>
      _ds.camStart(width: width, height: height, rotation: rotation);
  @override
  void camFrame(bool key, Uint8List data) => _ds.camFrame(key, data);
  @override
  void camWatch(List<String> ids) => _ds.camWatch(ids);
  @override
  void camKey(String id) => _ds.camKey(id);
  @override
  void camEnd() => _ds.camEnd();

  @override
  void raiseHand(bool up) => _ds.raiseHand(up);
  @override
  void readyStart() => _ds.readyStart();
  @override
  void readyAnswer(bool ready) => _ds.readyAnswer(ready);
  @override
  void readyForce() => _ds.readyForce();
  @override
  void readyCancel() => _ds.readyCancel();
}
