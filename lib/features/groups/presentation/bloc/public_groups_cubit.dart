import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/errors/exceptions.dart';
import '../../domain/entities/group.dart';
import 'groups_cubit.dart';

enum PublicGroupsStatus { loading, ready, failure }

class PublicGroupsState extends Equatable {
  const PublicGroupsState({
    this.status = PublicGroupsStatus.loading,
    this.groups = const [],
    this.errorKey,
    this.joiningId,
  });

  final PublicGroupsStatus status;

  /// Every public group, each flagged with [Group.isMember].
  final List<Group> groups;
  final String? errorKey;

  /// The group being joined right now (its button shows a spinner).
  final int? joiningId;

  PublicGroupsState copyWith({
    PublicGroupsStatus? status,
    List<Group>? groups,
    String? errorKey,
    int? joiningId,
    bool clearJoining = false,
  }) {
    return PublicGroupsState(
      status: status ?? this.status,
      groups: groups ?? this.groups,
      errorKey: errorKey ?? this.errorKey,
      joiningId: clearJoining ? null : (joiningId ?? this.joiningId),
    );
  }

  @override
  List<Object?> get props => [status, groups, errorKey, joiningId];
}

/// The "Public groups" page: lists every public group and joins one directly.
/// Joining goes through the app-wide [GroupsCubit] so the Groups tab refreshes.
class PublicGroupsCubit extends Cubit<PublicGroupsState> {
  PublicGroupsCubit(this._groups) : super(const PublicGroupsState());

  final GroupsCubit _groups;

  Future<void> load() async {
    try {
      final groups = await _groups.publicGroups();
      if (!isClosed) emit(state.copyWith(status: PublicGroupsStatus.ready, groups: groups));
    } on ServerException catch (e) {
      if (!isClosed) emit(state.copyWith(status: PublicGroupsStatus.failure, errorKey: e.message));
    } catch (_) {
      if (!isClosed) {
        emit(state.copyWith(status: PublicGroupsStatus.failure, errorKey: 'error_unknown'));
      }
    }
  }

  /// Joins [id] and returns the joined group's id. Throws [ServerException]
  /// for the widget to show (e.g. `group_not_found` when it went private).
  Future<int> join(int id) async {
    emit(state.copyWith(joiningId: id));
    try {
      final group = await _groups.joinPublic(id);
      return group.id;
    } finally {
      if (!isClosed) emit(state.copyWith(clearJoining: true));
    }
  }
}
