import 'package:equatable/equatable.dart';

import '../../domain/entities/group.dart';

enum GroupsStatus { initial, loading, success, failure }

class GroupsState extends Equatable {
  const GroupsState({
    this.status = GroupsStatus.initial,
    this.groups = const [],
    this.errorKey,
  });

  final GroupsStatus status;

  /// Every group the signed-in user is a member of.
  final List<Group> groups;
  final String? errorKey;

  Group? byId(int? id) {
    if (id == null) return null;
    for (final g in groups) {
      if (g.id == id) return g;
    }
    return null;
  }

  GroupsState copyWith({
    GroupsStatus? status,
    List<Group>? groups,
    String? errorKey,
    bool clearError = false,
  }) {
    return GroupsState(
      status: status ?? this.status,
      groups: groups ?? this.groups,
      errorKey: clearError ? null : (errorKey ?? this.errorKey),
    );
  }

  @override
  List<Object?> get props => [status, groups, errorKey];
}
