import 'package:equatable/equatable.dart';

enum GroupRole {
  owner,
  member;

  static GroupRole fromString(String? v) =>
      v == 'owner' ? GroupRole.owner : GroupRole.member;
}

/// A person inside a group.
class GroupMember extends Equatable {
  const GroupMember({
    required this.id,
    required this.name,
    this.avatarUrl,
    this.role = GroupRole.member,
  });

  final int id;
  final String name;
  final String? avatarUrl;
  final GroupRole role;

  bool get isOwner => role == GroupRole.owner;

  @override
  List<Object?> get props => [id, name, avatarUrl, role];
}

/// A private group: its rooms and favorites are visible only to its members.
/// A group with one member is a "watch alone" group.
class Group extends Equatable {
  const Group({
    required this.id,
    required this.name,
    required this.role,
    this.memberCount = 1,
    this.roomCount = 0,
    this.members = const [],
    this.inviteCode,
  });

  final int id;
  final String name;

  /// The signed-in user's role in this group.
  final GroupRole role;
  final int memberCount;
  final int roomCount;

  /// The first few members in the list response; all members in the detail.
  final List<GroupMember> members;

  /// Current invite code (owner only, detail response). Null = invites off.
  final String? inviteCode;

  bool get isOwner => role == GroupRole.owner;
  bool get isSolo => memberCount <= 1;

  Group copyWith({String? name, int? roomCount}) => Group(
    id: id,
    name: name ?? this.name,
    role: role,
    memberCount: memberCount,
    roomCount: roomCount ?? this.roomCount,
    members: members,
    inviteCode: inviteCode,
  );

  @override
  List<Object?> get props => [
    id,
    name,
    role,
    memberCount,
    roomCount,
    members,
    inviteCode,
  ];
}

/// A freshly created invite (`POST /api/groups/:id/invite`).
class GroupInvite extends Equatable {
  const GroupInvite({required this.code, required this.url});

  final String code;

  /// Shareable link (`<APP_URL>/join/<code>`), opens the app via app links.
  final String url;

  @override
  List<Object?> get props => [code, url];
}
