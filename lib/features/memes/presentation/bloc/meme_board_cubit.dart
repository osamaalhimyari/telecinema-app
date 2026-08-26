import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '/logic/socket/socket_cubit.dart';
import '../../domain/entities/sound_meme.dart';
import '../../domain/services/meme_player.dart';
import 'meme_board_state.dart';
import 'meme_library_cubit.dart';

/// The room's live soundboard: pressing a clip fires it on every device at once.
///
/// Room-scoped (created by `RoomPage`, closed with it) so a clip can never play
/// for someone who has left. The audio never travels over the socket — only the
/// clip id does — so stutter-tapping costs a handful of bytes per press instead
/// of re-sending the sound.
class MemeBoardCubit extends Cubit<MemeBoardState> {
  MemeBoardCubit(this._library, this._player, this._socket)
    : super(const MemeBoardState()) {
    _sub = _socket.on('meme_play').listen(_onRemotePress);
  }

  final MemeLibraryCubit _library;
  final MemePlayer _player;
  final SocketCubit _socket;

  StreamSubscription<dynamic>? _sub;

  /// This device's press counter, echoed back by the server so receivers can
  /// tell a genuine re-press from a duplicated delivery.
  int _seq = 0;

  /// Fires [meme] locally and tells the room to fire it too.
  ///
  /// Playing locally first is deliberate: the presser hears the sound with no
  /// round-trip, which is what makes rapid tapping feel like an instrument
  /// rather than a network request.
  void press(SoundMeme meme) {
    unawaited(_play(meme));
    _socket.emitEvent('meme_play', {'memeId': meme.id, 'seq': _seq++});
    emit(state.fired(meme.id, null));
  }

  /// Plays [meme] on this device only — used by the settings screen to audition
  /// a clip without inflicting it on the room.
  Future<void> preview(SoundMeme meme) => _play(meme);

  void _onRemotePress(dynamic data) {
    if (data is! Map) return;
    final memeId = (data['memeId'] as num?)?.toInt();
    if (memeId == null) return;

    final meme = _library.byId(memeId);
    // A clip this device has never heard of — the library is mid-refresh, or the
    // sender uploaded it seconds ago. Pull the list, then fire it.
    if (meme == null) {
      unawaited(_playAfterRefresh(memeId));
      return;
    }

    unawaited(_play(meme));
    final by = data['name'];
    emit(state.fired(memeId, by is String && by.isNotEmpty ? by : null));
  }

  Future<void> _playAfterRefresh(int memeId) async {
    await _library.refresh(force: true);
    final meme = _library.byId(memeId);
    if (meme == null || isClosed) return;
    await _play(meme);
    if (!isClosed) emit(state.fired(memeId, null));
  }

  /// Resolves the clip's local audio (downloading it if this device cleared its
  /// cache) and hands it to the player.
  Future<void> _play(SoundMeme meme) async {
    final path = await _library.ensureLocal(meme);
    if (path == null || isClosed) return;
    await _player.play(meme.id, path);
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    // Silence anything mid-clip; the room is going away.
    await _player.stopAll();
    return super.close();
  }
}
