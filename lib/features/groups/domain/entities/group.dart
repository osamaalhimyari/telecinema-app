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

/// A group: its rooms and favorites are visible only to its members. A group
/// with one member is a "watch alone" group. The owner can make it public so
/// anyone can find and join it.
class Group extends Equatable {
  const Group({
    required this.id,
    required this.name,
    required this.role,
    this.memberCount = 1,
    this.roomCount = 0,
    this.members = const [],
    this.inviteCode,
    this.isPublic = false,
    this.isMember = true,
    this.isLegacy = false,
    this.muted = false,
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

  /// Public groups are listed for everyone and anyone signed in can join.
  final bool isPublic;

  /// False only for a row of the public-groups list the user has not joined.
  /// Decide Join vs Open from this, never from [role] (a non-member's role is
  /// null on the wire, which parses as [GroupRole.member]).
  final bool isMember;

  /// The pre-groups legacy group (only if the server sends `isLegacy`). It
  /// cannot be made public.
  final bool isLegacy;

  /// The signed-in member muted this group: no group-wide pushes (new room,
  /// reminders, "invite everyone"). Direct invites still arrive.
  final bool muted;

  bool get isOwner => role == GroupRole.owner;
  bool get isSolo => memberCount <= 1;

  Group copyWith({String? name, int? roomCount, bool? isPublic, bool? muted}) => Group(
    id: id,
    name: name ?? this.name,
    role: role,
    memberCount: memberCount,
    roomCount: roomCount ?? this.roomCount,
    members: members,
    inviteCode: inviteCode,
    isPublic: isPublic ?? this.isPublic,
    isMember: isMember,
    isLegacy: isLegacy,
    muted: muted ?? this.muted,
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
    isPublic,
    isMember,
    isLegacy,
    muted,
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
