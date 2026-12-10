import 'package:equatable/equatable.dart';

/// A viewer present in the room (used by both the presence list and the
/// "waiting for slow viewers" buffer gate). [id] is the viewer's socket id;
/// [userId] / [avatarUrl] are filled for signed-in viewers when the server
/// sends them (`room_users`).
class PresenceUser extends Equatable {
  const PresenceUser({required this.id, required this.name, this.userId, this.avatarUrl});

  final String id;
  final String name;
  final int? userId;
  final String? avatarUrl;

  factory PresenceUser.fromJson(Map<String, dynamic> json) {
    final rawUid = json['userId'];
    final avatar = json['avatarUrl']?.toString();
    return PresenceUser(
      id: json['id']?.toString() ?? '',
      name: (json['name'] ?? 'Anonymous').toString(),
      userId: rawUid is num ? rawUid.toInt() : int.tryParse('${rawUid ?? ''}'),
      avatarUrl: (avatar == null || avatar.isEmpty) ? null : avatar,
    );
  }

  static List<PresenceUser> listFrom(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((m) => PresenceUser.fromJson(Map<String, dynamic>.from(m)))
        .toList(growable: false);
  }

  @override
  List<Object?> get props => [id, name, userId, avatarUrl];
}
