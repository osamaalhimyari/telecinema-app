import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/logic/storage/key_value_storage.dart';
import '/logic/storage/shared_prefs_storage.dart';
import '../../data/release_alert.dart';
import '../../data/releases_remote_datasource.dart';

class ReleasesState extends Equatable {
  const ReleasesState({
    this.alerts = const [],
    this.muted = const {},
    this.seenAt,
    this.loading = false,
  });

  final List<ReleaseAlert> alerts;

  /// Titles I turned off.
  final Set<String> muted;

  /// When the bell list was last opened on this device (null = never).
  final DateTime? seenAt;
  final bool loading;

  /// Titles that had an alert — they get a bell mark beside the heart.
  Set<String> get notifiedIds => {for (final a in alerts) a.mediaId};

  int get unread => alerts.where((a) => seenAt == null || a.createdAt.isAfter(seenAt!)).length;

  bool isMuted(String mediaId) => muted.contains(mediaId);

  ReleasesState copyWith({List<ReleaseAlert>? alerts, Set<String>? muted, DateTime? seenAt, bool? loading}) =>
      ReleasesState(
        alerts: alerts ?? this.alerts,
        muted: muted ?? this.muted,
        seenAt: seenAt ?? this.seenAt,
        loading: loading ?? this.loading,
      );

  @override
  List<Object?> get props => [alerts.map((a) => a.id).toList(), muted.toList()..sort(), seenAt, loading];
}

/// App-wide release alerts: loaded on sign-in and when the bell list opens.
class ReleasesCubit extends Cubit<ReleasesState> {
  ReleasesCubit(this._ds, this._storage)
    : super(ReleasesState(seenAt: DateTime.tryParse(_storage.getString(StorageKeys.releasesSeenAt) ?? '')));

  final ReleasesRemoteDataSource _ds;
  final KeyValueStorage _storage;

  Future<void> load() async {
    emit(state.copyWith(loading: true));
    try {
      final r = await _ds.load();
      if (!isClosed) emit(state.copyWith(alerts: r.alerts, muted: r.muted, loading: false));
    } catch (_) {
      if (!isClosed) emit(state.copyWith(loading: false));
    }
  }

  /// The list was opened: everything in it counts as seen.
  void markSeen() {
    final now = DateTime.now();
    _storage.setString(StorageKeys.releasesSeenAt, now.toIso8601String());
    emit(state.copyWith(seenAt: now));
  }

  /// Turns a title's alerts off / on. Returns false when the server refused.
  Future<bool> setMuted(String mediaId, bool muted) async {
    final before = state.muted;
    final next = {...before};
    muted ? next.add(mediaId) : next.remove(mediaId);
    emit(state.copyWith(muted: next));
    try {
      await _ds.setMuted(mediaId, muted);
      return true;
    } catch (_) {
      if (!isClosed) emit(state.copyWith(muted: before));
      return false;
    }
  }

  void reset() => emit(const ReleasesState());
}
