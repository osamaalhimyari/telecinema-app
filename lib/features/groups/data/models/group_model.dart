import '../../domain/entities/group.dart';

/// Parses the group JSON of `/api/groups*` (see IMPLEMENTATION_BACKEND.md 5.3).
/// Tolerant of missing fields so a list row and a detail response share it.
class GroupModel {
  GroupModel._();

  static Group fromJson(Map<String, dynamic> json) {
    final members = json['members'] is List
        ? (json['members'] as List)
              .whereType<Map>()
              .map((m) => memberFromJson(Map<String, dynamic>.from(m)))
              .toList(growable: false)
        : const <GroupMember>[];
    return Group(
      id: _int(json['id']),
      name: (json['name'] ?? '').toString(),
      role: GroupRole.fromString(json['role']?.toString()),
      memberCount: json['memberCount'] == null
          ? (members.isEmpty ? 1 : members.length)
          : _int(json['memberCount']),
      roomCount: _int(json['roomCount']),
      members: members,
      // Backend sends `invite: {code, url}` to the owner only.
      inviteCode: _str(
        json['invite'] is Map ? (json['invite'] as Map)['code'] : json['inviteCode'],
      ),
      isPublic: json['isPublic'] == true,
      // Only the public-groups list sends `isMember`; every other response is
      // a group the user already belongs to.
      isMember: json['isMember'] is bool ? json['isMember'] as bool : true,
      isLegacy: json['isLegacy'] == true,
      muted: json['muted'] == true,
    );
  }

  static GroupMember memberFromJson(Map<String, dynamic> json) => GroupMember(
    id: _int(json['id'] ?? json['userId']),
    name: (json['name'] ?? json['fullName'] ?? '').toString(),
    avatarUrl: _str(json['avatarUrl']),
    role: GroupRole.fromString(json['role']?.toString()),
  );

  static int _int(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? '') ?? 0;
  }

  static String? _str(dynamic v) {
    final s = v?.toString() ?? '';
    return s.isEmpty ? null : s;
  }
}
