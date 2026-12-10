import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/errors/exceptions.dart';
import '../../domain/entities/group.dart';
import 'groups_cubit.dart';

enum GroupDetailStatus { loading, ready, notFound, failure }

class GroupDetailState extends Equatable {
  const GroupDetailState({
    this.status = GroupDetailStatus.loading,
    this.group,
    this.invite,
    this.errorKey,
    this.busy = false,
  });

  final GroupDetailStatus status;
  final Group? group;

  /// The invite created in this session (code + shareable link).
  final GroupInvite? invite;
  final String? errorKey;
  final bool busy;

  GroupDetailState copyWith({
    GroupDetailStatus? status,
    Group? group,
    GroupInvite? invite,
    bool clearInvite = false,
    String? errorKey,
    bool? busy,
  }) {
    return GroupDetailState(
      status: status ?? this.status,
      group: group ?? this.group,
      invite: clearInvite ? null : (invite ?? this.invite),
      errorKey: errorKey ?? this.errorKey,
      busy: busy ?? this.busy,
    );
  }

  @override
  List<Object?> get props => [status, group, invite, errorKey, busy];
}

/// One group page: full member list and the owner's invite/member actions.
/// Mutations go through the app-wide [GroupsCubit] so the Groups tab refreshes
/// too; they throw [ServerException] for the widget to show.
class GroupDetailCubit extends Cubit<GroupDetailState> {
  GroupDetailCubit(this._groups, this.groupId) : super(const GroupDetailState());

  final GroupsCubit _groups;
  final int groupId;

  Future<void> load() async {
    try {
      final group = await _groups.detail(groupId);
      emit(state.copyWith(status: GroupDetailStatus.ready, group: group));
    } on ServerException catch (e) {
      final notFound = e.statusCode == 404 || e.message == 'group_not_found';
      emit(state.copyWith(
        status: notFound ? GroupDetailStatus.notFound : GroupDetailStatus.failure,
        errorKey: e.message,
      ));
    } catch (_) {
      emit(state.copyWith(status: GroupDetailStatus.failure, errorKey: 'error_unknown'));
    }
  }

  Future<GroupInvite> createInvite() => _busy(() async {
    final invite = await _groups.createInvite(groupId);
    emit(state.copyWith(invite: invite));
    return invite;
  });

  Future<void> disableInvite() => _busy(() async {
    await _groups.disableInvite(groupId);
    emit(state.copyWith(clearInvite: true));
    await load();
  });

  Future<void> rename(String name) => _busy(() async {
    await _groups.rename(groupId, name);
    await load();
  });

  /// Owner only: makes the group public or private again.
  Future<void> setPublic(bool isPublic) => _busy(() async {
    await _groups.setPublic(groupId, isPublic: isPublic);
    await load();
  });

  /// Mutes / unmutes the group for me. Optimistic (not [busy]): the bell
  /// flips at once and flips back before rethrowing if the request fails.
  Future<bool> setMuted(bool muted) async {
    final before = state.group;
    if (before != null) emit(state.copyWith(group: before.copyWith(muted: muted)));
    try {
      final result = await _groups.setMuted(groupId, muted: muted);
      final g = state.group;
      if (!isClosed && g != null && g.muted != result) {
        emit(state.copyWith(group: g.copyWith(muted: result)));
      }
      return result;
    } catch (_) {
      final g = state.group;
      if (!isClosed && before != null && g != null) {
        emit(state.copyWith(group: g.copyWith(muted: before.muted)));
      }
      rethrow;
    }
  }

  Future<void> delete() => _busy(() => _groups.delete(groupId));

  Future<void> removeMember(int userId) => _busy(() async {
    await _groups.removeMember(groupId, userId);
    await load();
  });

  /// The signed-in member leaves (no reload — the page closes).
  Future<void> leave(int myUserId) => _busy(() => _groups.removeMember(groupId, myUserId));

  Future<T> _busy<T>(Future<T> Function() op) async {
    emit(state.copyWith(busy: true));
    try {
      return await op();
    } finally {
      if (!isClosed) emit(state.copyWith(busy: false));
    }
  }
}
