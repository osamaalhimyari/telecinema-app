import 'package:equatable/equatable.dart';

/// The signed-in account, as returned by `/api/auth/google` and `/api/auth/me`.
/// Name, email and avatar come from the user's Google profile on the server.
class AppUser extends Equatable {
  const AppUser({
    required this.id,
    required this.name,
    required this.email,
    this.avatarUrl,
  });

  final int id;
  final String name;
  final String email;
  final String? avatarUrl;

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
    id: json['id'] is num
        ? (json['id'] as num).toInt()
        : int.tryParse('${json['id']}') ?? 0,
    name: (json['name'] ?? json['fullName'] ?? '').toString(),
    email: (json['email'] ?? '').toString(),
    avatarUrl: _str(json['avatarUrl']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'avatarUrl': avatarUrl,
  };

  static String? _str(dynamic v) {
    final s = v?.toString() ?? '';
    return s.isEmpty ? null : s;
  }

  @override
  List<Object?> get props => [id, name, email, avatarUrl];
}
