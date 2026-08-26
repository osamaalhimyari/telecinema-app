import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '/logic/socket/socket_cubit.dart';
import '../../domain/entities/sound_meme.dart';
import '../../domain/repositories/meme_repository.dart';
import '../../domain/services/meme_player.dart';
import 'meme_library_state.dart';

/// App-lifetime owner of the shared soundboard.
///
/// Mirrors the emoji catalogue's load path — cache first, server second, retry
/// on room entry — with one addition that matters here: **prefetch**. Clips are
/// tiny, and a press has to be instant on every device at once, so as soon as
/// the list is known every missing clip is pulled down in the background. That
/// is what "one person adds a sound and everybody has it" actually means in
/// practice; the download-on-press path below is only the safety net for a clip
/// that hasn't finished prefetching yet.
class MemeLibraryCubit extends Cubit<MemeLibraryState> {
  MemeLibraryCubit(this._repo, this._player, this._socket)
    : super(const MemeLibraryState()) {
    // A clip added anywhere, or removed in the admin panel, changes the shared
    // library for everyone — refresh rather than waiting for the next launch.
    _addedSub = _socket.on('meme_added').listen((_) => refresh(force: true));
    _updatedSub = _socket.on('meme_library_updated').listen((_) => refresh(force: true));
  }

  final MemeRepository _repo;
  final MemePlayer _player;
  final SocketCubit _socket;

  StreamSubscription<dynamic>? _addedSub;
  StreamSubscription<dynamic>? _updatedSub;

  /// Guards against a launch fetch and a room-entry retry running at once.
  Future<void>? _inFlight;

  /// How many clips are fetched at a time during prefetch. Small on purpose —
  /// this runs behind a video stream and must not compete with it.
  static const _prefetchConcurrency = 3;

  /// Reads the cache, refreshes from the server, then prefetches the audio.
  Future<void> load() async {
    final cached = _repo.cached();
    if (cached != null) {
      emit(
        state.copyWith(
          library: cached,
          source: MemeLibrarySource.cache,
          cachedIds: _cachedIdsFor(cached.memes),
        ),
      );
    }
    await refresh();
  }

  /// Retries only when the server has not confirmed the list yet — called when a
  /// room opens, so a launch that happened offline still catches up.
  Future<void> ensureFresh() async {
    if (!state.isStale) return;
    await refresh();
  }

  Future<void> refresh({bool force = false}) {
    final running = _inFlight;
    if (running != null) return running;

    final future = _refresh(force: force).whenComplete(() => _inFlight = null);
    _inFlight = future;
    return future;
  }

  Future<void> _refresh({required bool force}) async {
    if (isClosed) return;
    emit(state.copyWith(isRefreshing: true, clearError: true));

    final known = force ? null : state.library.revision;
    final result = await _repo.refresh(knownRevision: known);
    if (isClosed) return;

    result.fold(
      (failure) => emit(state.copyWith(isRefreshing: false, errorKey: failure.message)),
      (library) {
        final next = library ?? state.library;
        emit(
          state.copyWith(
            library: next,
            source: MemeLibrarySource.server,
            isRefreshing: false,
            cachedIds: _cachedIdsFor(next.memes),
            clearError: true,
          ),
        );
        unawaited(prefetch());
      },
    );
  }

  /// Pulls down the audio of every clip that isn't cached yet, a few at a time.
  /// Safe to call repeatedly — already-cached clips are skipped.
  Future<void> prefetch() async {
    final missing = state.memes.where((m) => !_repo.isCached(m)).toList();
    if (missing.isEmpty) return;

    for (var i = 0; i < missing.length; i += _prefetchConcurrency) {
      if (isClosed) return;
      final batch = missing.skip(i).take(_prefetchConcurrency);
      await Future.wait(batch.map(_download));
    }
  }

  /// The clip with this id, or null when the list doesn't carry it (yet).
  SoundMeme? byId(int id) {
    for (final meme in state.memes) {
      if (meme.id == id) return meme;
    }
    return null;
  }

  /// Ensures [meme]'s audio is local and returns its path, or null if it can't
  /// be fetched right now.
  Future<String?> ensureLocal(SoundMeme meme) async {
    if (_repo.isCached(meme)) return _repo.ensureLocal(meme);
    return _download(meme);
  }

  Future<String?> _download(SoundMeme meme) async {
    if (isClosed) return null;
    emit(state.copyWith(downloading: {...state.downloading, meme.id}));

    final path = await _repo.ensureLocal(meme);
    if (isClosed) return path;

    emit(
      state.copyWith(
        downloading: {...state.downloading}..remove(meme.id),
        cachedIds: path != null ? {...state.cachedIds, meme.id} : state.cachedIds,
      ),
    );
    return path;
  }

  /// Uploads a clip. On success the server tells every other client to refresh,
  /// so the sound appears on their board without anyone re-entering the room.
  Future<bool> upload({
    required String filePath,
    required String name,
    required int durationMs,
    String? uploaderName,
  }) async {
    emit(state.copyWith(isUploading: true, clearError: true));

    final result = await _repo.upload(
      filePath: filePath,
      name: name,
      durationMs: durationMs,
      uploaderName: uploaderName,
    );
    if (isClosed) return false;

    return result.fold(
      (failure) {
        emit(state.copyWith(isUploading: false, errorKey: failure.message));
        return false;
      },
      (_) {
        emit(state.copyWith(isUploading: false, clearError: true));
        // Pick up the new clip (and its id) from the authoritative list.
        unawaited(refresh(force: true));
        return true;
      },
    );
  }

  /// Frees the on-device audio. The board keeps every clip listed — pressing one
  /// re-downloads it — which is the point: clearing costs space, not access.
  Future<void> clearCache() async {
    await _repo.clearCache();
    await _player.forgetAll();
    if (isClosed) return;
    emit(state.copyWith(cachedIds: const <int>{}));
  }

  /// Bytes currently used by cached clips, for the settings screen.
  Future<int> cachedBytes() => _repo.cachedBytes();

  Set<int> _cachedIdsFor(List<SoundMeme> memes) => {
    for (final m in memes)
      if (_repo.isCached(m)) m.id,
  };

  @override
  Future<void> close() {
    _addedSub?.cancel();
    _updatedSub?.cancel();
    return super.close();
  }
}
