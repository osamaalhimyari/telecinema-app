import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '/logic/socket/socket_cubit.dart';
import '../../data/bundled_catalog.dart';
import '../../domain/repositories/emoji_repository.dart';
import '../../domain/services/reaction_haptics.dart';
import 'emoji_catalog_state.dart';

/// App-lifetime owner of the reaction catalogue.
///
/// The load order is what makes the palette feel instant *and* stay correct:
///
///   1. The bundled catalogue is the initial state, so the very first frame has
///      emojis even on a fresh install with no network.
///   2. [load] (called once at launch) swaps in the disk cache synchronously,
///      then asks the server in the background.
///   3. A failed launch fetch leaves the state stale; [ensureFresh] — called
///      when a room opens — retries. Rooms are exactly where reactions are
///      used, so that is the natural second chance.
///   4. An admin saving in the panel emits `emoji_catalog_updated`, which
///      re-fetches immediately without waiting for the next launch.
///
/// Every hop pushes the catalogue into [ReactionHaptics], so vibrations and the
/// palette can never disagree about which emoji does what.
class EmojiCatalogCubit extends Cubit<EmojiCatalogState> {
  EmojiCatalogCubit(this._repo, this._haptics, this._socket)
    : super(EmojiCatalogState(catalog: buildBundledCatalog())) {
    _haptics.updateCatalog(state.catalog);
    // Safe to subscribe before the socket connects — SocketCubit buffers its
    // per-event controllers (mirrors AppUpdateCubit's version push).
    _pushSub = _socket.on('emoji_catalog_updated').listen((_) => refresh(force: true));
  }

  final EmojiRepository _repo;
  final ReactionHaptics _haptics;
  final SocketCubit _socket;

  StreamSubscription<dynamic>? _pushSub;

  /// Guards against a launch fetch and a room-entry retry running at once.
  Future<void>? _inFlight;

  /// Reads the cache, then refreshes from the server. Call once, at launch.
  Future<void> load() async {
    final cached = _repo.cached();
    if (cached != null) {
      _haptics.updateCatalog(cached);
      emit(state.copyWith(catalog: cached, source: EmojiCatalogSource.cache));
    }
    await refresh();
  }

  /// Retries only when the server has not confirmed the catalogue yet. Called
  /// when a room opens, so a launch that happened offline still catches up.
  Future<void> ensureFresh() async {
    if (!state.isStale) return;
    await refresh();
  }

  /// Fetches from the server. [force] re-fetches even when already fresh — used
  /// by the admin push, where the point is that the catalogue *did* change.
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

    // The bundled catalogue carries an empty revision, so a first launch always
    // asks for the full body rather than claiming to know a revision.
    final known = force ? null : state.catalog.revision;
    final result = await _repo.refresh(knownRevision: known);
    if (isClosed) return;

    result.fold(
      (failure) => emit(
        state.copyWith(isRefreshing: false, errorKey: failure.message),
      ),
      (catalog) {
        if (catalog != null) _haptics.updateCatalog(catalog);
        emit(
          state.copyWith(
            // null means "unchanged" — keep the catalogue already in hand.
            catalog: catalog ?? state.catalog,
            source: EmojiCatalogSource.server,
            isRefreshing: false,
            clearError: true,
          ),
        );
      },
    );
  }

  @override
  Future<void> close() {
    _pushSub?.cancel();
    return super.close();
  }
}
