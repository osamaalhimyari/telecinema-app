import 'dart:typed_data';

import '../../data/datasources/watch_socket_datasource.dart';
import '../entities/chat_message.dart';
import '../entities/draw_event.dart';
import '../entities/playback_sync.dart';
import '../entities/presence_user.dart';
import '../entities/reaction_event.dart';
import '../entities/room_extras.dart';
import '../entities/source_change.dart';
import '../entities/subtitle_settings.dart';
import '../entities/typing_event.dart';

/// The realtime room contract. Streams surface server events; the `send*`
/// methods relay user intent. Transport health is observed separately via the
/// global `SocketCubit`, so these don't return `Either`.
abstract class WatchRepository {
  void join(String slug);
  void leave();

  Stream<PlaybackSync> get sync;
  Stream<PlaybackSync> get forceResync;
  Stream<List<ChatMessage>> get chatHistory;
  Stream<ChatMessage> get chat;
  Stream<String?> get chatThrottled;

  /// Socket connectivity transitions — drives the chat outbox flush on reconnect.
  Stream<bool> get connected;
  Stream<int> get viewerCount;
  Stream<List<PresenceUser>> get presence;
  Stream<List<PresenceUser>> get waitState;
  Stream<SourceChange> get sourceChanged;
  Stream<String> get subtitleChanged;
  Stream<SubtitleSettings> get subtitleSettings;
  Stream<ReactionEvent> get reaction;
  Stream<DrawEvent> get draw;
  Stream<TypingEvent> get typing;
  Stream<void> get roomDeleted;

  /// The room got its (new) video — reload it.
  Stream<void> get roomVideoReady;

  /// The room was moved to another group — emits the new group id.
  Stream<int> get roomMoved;

  /// The room everyone here is taken to ("take everyone to another room").
  Stream<({String slug, String name})> get roomTransfer;

  /// This client lost (or never had) access to the room.
  Stream<void> get accessRevoked;
  Stream<VoiceEvent> get voice;
  Stream<LiveEvent> get live;
  Stream<CameraEvent> get camera;
  String? get mySocketId;

  Stream<List<RaisedHand>> get hands;
  Stream<RaisedHand> get handRaised;
  Stream<RoomHostInfo> get roomHost;
  Stream<String> get controlDenied;
  Stream<ReadyCheck> get readyCheck;
  Stream<bool> get readyDone;
  Stream<double> get resumeOffer;
  Stream<List<RsvpItem>> get rsvp;
  Stream<EpisodeChange> get episodeChanged;
  Stream<void> get episodesChanged;

  /// This client's current socket id (changes on reconnect).
  String? get socketId;

  void sendControl({required String action, double? currentTime, double? rate});
  void sendChat(String text, {String? clientId, String? audioUrl, int? durationMs, bool asMoby = false});
  void sendReaction(String emoji);
  void sendDraw({
    required String strokeId,
    required String color,
    required List<List<double>> points,
    required bool done,
  });
  void sendTyping(bool typing);
  void setBuffering(bool buffering);
  void requestResync();
  void changeSource(String url);
  void setSubtitleSettings({double? offset, int? weight, int? size});

  void voiceStart(String mimeType);
  void voiceChunk(List<int> bytes);
  void voiceEnd();

  void liveStart();
  void liveFrame(Uint8List frame);
  void liveEnd();

  void camStart({required int width, required int height, required int rotation});
  void camFrame(bool key, Uint8List data);
  void camWatch(List<String> ids);
  void camKey(String id);
  void camEnd();

  void raiseHand(bool up);
  void readyStart();
  void readyAnswer(bool ready);
  void readyForce();
  void readyCancel();
}
