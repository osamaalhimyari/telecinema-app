import 'package:equatable/equatable.dart';

String? _str(dynamic v) {
  final s = v?.toString();
  return (s == null || s.isEmpty) ? null : s;
}

/// A viewer with a raised hand (`hands`) or the one who just raised it
/// (`hand_raised`). [id] is the socket id.
class RaisedHand extends Equatable {
  const RaisedHand({required this.id, required this.name, this.avatarUrl});

  final String id;
  final String name;
  final String? avatarUrl;

  factory RaisedHand.fromJson(Map<String, dynamic> json) => RaisedHand(
    id: json['id']?.toString() ?? '',
    name: (json['name'] ?? '').toString(),
    avatarUrl: _str(json['avatarUrl']),
  );

  static List<RaisedHand> listFrom(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((m) => RaisedHand.fromJson(Map<String, dynamic>.from(m)))
        .where((h) => h.id.isNotEmpty)
        .toList(growable: false);
  }

  @override
  List<Object?> get props => [id, name, avatarUrl];
}

/// What a member other than the room's creator may be allowed to do.
enum RoomAction { control, add, edit, subtitles, delete, transfer }

/// One member's (or "all members") privileges: playback, add videos, edit /
/// delete videos, the room's general subtitle, deleting the whole room, and
/// taking everyone to another room.
class RoomActionSet extends Equatable {
  const RoomActionSet({
    this.control = true,
    this.add = false,
    this.edit = false,
    this.subtitles = true,
    this.delete = false,
    this.transfer = false,
  });

  /// Everything allowed (the room's creator).
  const RoomActionSet.everything()
    : control = true,
      add = true,
      edit = true,
      subtitles = true,
      delete = true,
      transfer = true;

  final bool control;
  final bool add;
  final bool edit;
  final bool subtitles;
  final bool delete;
  final bool transfer;

  bool can(RoomAction action) => switch (action) {
    RoomAction.control => control,
    RoomAction.add => add,
    RoomAction.edit => edit,
    RoomAction.subtitles => subtitles,
    RoomAction.delete => delete,
    RoomAction.transfer => transfer,
  };

  RoomActionSet withAction(RoomAction action, bool on) => RoomActionSet(
    control: action == RoomAction.control ? on : control,
    add: action == RoomAction.add ? on : add,
    edit: action == RoomAction.edit ? on : edit,
    subtitles: action == RoomAction.subtitles ? on : subtitles,
    delete: action == RoomAction.delete ? on : delete,
    transfer: action == RoomAction.transfer ? on : transfer,
  );

  /// Missing keys keep [base]'s value.
  factory RoomActionSet.fromJson(dynamic raw, {RoomActionSet base = const RoomActionSet()}) {
    if (raw is! Map) return base;
    bool pick(String key, bool fallback) => raw[key] is bool ? raw[key] as bool : fallback;
    return RoomActionSet(
      control: pick('control', base.control),
      add: pick('add', base.add),
      edit: pick('edit', base.edit),
      subtitles: pick('subtitles', base.subtitles),
      delete: pick('delete', base.delete),
      transfer: pick('transfer', base.transfer),
    );
  }

  Map<String, bool> toJson() => {
    'control': control,
    'add': add,
    'edit': edit,
    'subtitles': subtitles,
    'delete': delete,
    'transfer': transfer,
  };

  @override
  List<Object?> get props => [control, add, edit, subtitles, delete, transfer];
}

/// The room's privileges from `room_host`: the "all members" set plus the
/// members who have their own set (keyed by user id).
class RoomPermissions extends Equatable {
  const RoomPermissions({required this.all, this.users = const {}});

  final RoomActionSet all;
  final Map<int, RoomActionSet> users;

  /// What [userId] may do (a guest follows "all members").
  RoomActionSet forUser(int? userId) => (userId == null ? null : users[userId]) ?? all;

  /// Null when [raw] isn't a permissions object (an older server).
  static RoomPermissions? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    final all = RoomActionSet.fromJson(raw['all']);
    final users = <int, RoomActionSet>{};
    final rawUsers = raw['users'];
    if (rawUsers is Map) {
      rawUsers.forEach((k, v) {
        final id = int.tryParse('$k');
        if (id != null && v is Map) users[id] = RoomActionSet.fromJson(v, base: all);
      });
    }
    return RoomPermissions(all: all, users: users);
  }

  @override
  List<Object?> get props => [all, users];
}

/// A group member in the creator's privileges sheet
/// (`GET /rooms/:slug/permissions`).
class RoomPermissionMember extends Equatable {
  const RoomPermissionMember({
    required this.id,
    required this.name,
    this.avatarUrl,
    this.custom = false,
    required this.permissions,
  });

  final int id;
  final String name;
  final String? avatarUrl;

  /// True when the member has their own set (else they follow "all members").
  final bool custom;
  final RoomActionSet permissions;

  RoomPermissionMember copyWith({RoomActionSet? permissions}) => RoomPermissionMember(
    id: id,
    name: name,
    avatarUrl: avatarUrl,
    custom: custom,
    permissions: permissions ?? this.permissions,
  );

  @override
  List<Object?> get props => [id, name, avatarUrl, custom, permissions];
}

/// `GET/PUT /rooms/:slug/permissions` data: "all members" plus every member
/// (the creator is not listed).
class RoomPermissionsData extends Equatable {
  const RoomPermissionsData({required this.all, this.members = const []});

  final RoomActionSet all;
  final List<RoomPermissionMember> members;

  factory RoomPermissionsData.fromJson(dynamic raw) {
    final map = raw is Map ? raw : const {};
    final all = RoomActionSet.fromJson(map['all']);
    final rawMembers = map['members'];
    final members = <RoomPermissionMember>[];
    if (rawMembers is List) {
      for (final m in rawMembers.whereType<Map>()) {
        final id = m['id'] is num ? (m['id'] as num).toInt() : int.tryParse('${m['id']}');
        if (id == null) continue;
        members.add(
          RoomPermissionMember(
            id: id,
            name: (m['name'] ?? '').toString(),
            avatarUrl: _str(m['avatarUrl']),
            custom: m['custom'] == true,
            permissions: RoomActionSet.fromJson(m['permissions'], base: all),
          ),
        );
      }
    }
    return RoomPermissionsData(all: all, members: members);
  }

  @override
  List<Object?> get props => [all, members];
}

/// `room_host`: whether only the hosts may control playback, who they are, and
/// (newer servers) the members' privileges.
class RoomHostInfo extends Equatable {
  const RoomHostInfo({required this.hostOnly, required this.hostUserIds, this.permissions});

  final bool hostOnly;
  final List<int> hostUserIds;

  /// Null from an older server that sends no `permissions`.
  final RoomPermissions? permissions;

  factory RoomHostInfo.fromJson(Map<String, dynamic> json) {
    final raw = json['hostUserIds'];
    return RoomHostInfo(
      hostOnly: json['hostOnly'] == true,
      hostUserIds: raw is List
          ? raw
                .map((v) => v is num ? v.toInt() : int.tryParse('$v'))
                .whereType<int>()
                .toList(growable: false)
          : const [],
      permissions: RoomPermissions.tryParse(json['permissions']),
    );
  }

  @override
  List<Object?> get props => [hostOnly, hostUserIds, permissions];
}

/// One viewer's answer in a running ready check: true / false / null (waiting).
class ReadyEntry extends Equatable {
  const ReadyEntry({required this.id, required this.name, this.avatarUrl, this.ready});

  final String id;
  final String name;
  final String? avatarUrl;
  final bool? ready;

  factory ReadyEntry.fromJson(Map<String, dynamic> json) => ReadyEntry(
    id: json['id']?.toString() ?? '',
    name: (json['name'] ?? '').toString(),
    avatarUrl: _str(json['avatarUrl']),
    ready: json['ready'] is bool ? json['ready'] as bool : null,
  );

  @override
  List<Object?> get props => [id, name, avatarUrl, ready];
}

/// `ready_check`: a running "everyone ready?" poll.
class ReadyCheck extends Equatable {
  const ReadyCheck({
    required this.by,
    required this.byName,
    required this.endsAt,
    required this.users,
  });

  /// Socket id of the starter.
  final String by;
  final String byName;
  final DateTime endsAt;
  final List<ReadyEntry> users;

  factory ReadyCheck.fromJson(Map<String, dynamic> json) {
    final raw = json['users'];
    final ends = json['endsAt'];
    return ReadyCheck(
      by: json['by']?.toString() ?? '',
      byName: (json['byName'] ?? '').toString(),
      endsAt: ends is num
          ? DateTime.fromMillisecondsSinceEpoch(ends.toInt())
          : DateTime.now().add(const Duration(seconds: 60)),
      users: raw is List
          ? raw
                .whereType<Map>()
                .map((m) => ReadyEntry.fromJson(Map<String, dynamic>.from(m)))
                .toList(growable: false)
          : const [],
    );
  }

  @override
  List<Object?> get props => [by, byName, endsAt, users];
}

/// [pending]: invited, no answer yet.
enum RsvpAnswer { coming, later, declined, pending }

/// One member's answer to an invite or to a scheduled watch time.
class RsvpItem extends Equatable {
  const RsvpItem({required this.userId, required this.name, this.avatarUrl, required this.answer, this.note});

  final int userId;
  final String name;
  final String? avatarUrl;
  final RsvpAnswer answer;

  /// Short text written with the answer.
  final String? note;

  static RsvpItem? fromJson(Map<String, dynamic> json) {
    final raw = json['userId'];
    final uid = raw is num ? raw.toInt() : int.tryParse('$raw');
    final answer = RsvpAnswer.values.asNameMap()[json['answer']];
    if (uid == null || answer == null) return null;
    return RsvpItem(
      userId: uid,
      name: (json['name'] ?? '').toString(),
      avatarUrl: _str(json['avatarUrl']),
      answer: answer,
      note: _str(json['note']),
    );
  }

  /// Parses `{items:[...]}` (or a bare list).
  static List<RsvpItem> listFrom(dynamic raw) {
    final list = raw is Map ? raw['items'] : raw;
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((m) => RsvpItem.fromJson(Map<String, dynamic>.from(m)))
        .whereType<RsvpItem>()
        .toList(growable: false);
  }

  @override
  List<Object?> get props => [userId, name, avatarUrl, answer, note];
}

int? _intOrNull(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

/// One episode of a series room (`GET /rooms/:slug/episodes`).
class Episode extends Equatable {
  const Episode({
    required this.id,
    required this.position,
    required this.title,
    required this.isCurrent,
    this.lastPosition,
  });

  final int id;

  /// 1-based order in the list.
  final int position;
  final String title;
  final bool isCurrent;

  /// Where the group stopped in this episode (seconds), or null.
  final double? lastPosition;

  static Episode? fromJson(Map<String, dynamic> json) {
    final id = _intOrNull(json['id']);
    if (id == null) return null;
    return Episode(
      id: id,
      position: _intOrNull(json['position']) ?? 0,
      title: (json['title'] ?? '').toString(),
      isCurrent: json['isCurrent'] == true,
      lastPosition: (json['lastPosition'] as num?)?.toDouble(),
    );
  }

  @override
  List<Object?> get props => [id, position, title, isCurrent, lastPosition];
}

/// The episode list: `{ currentEpisodeId, items }`, ordered by position.
class EpisodeList {
  const EpisodeList({this.currentEpisodeId, this.items = const []});

  final int? currentEpisodeId;
  final List<Episode> items;

  factory EpisodeList.fromJson(dynamic raw) {
    if (raw is! Map) return const EpisodeList();
    final list = raw['items'];
    final items = list is List
        ? (list
              .whereType<Map>()
              .map((m) => Episode.fromJson(Map<String, dynamic>.from(m)))
              .whereType<Episode>()
              .toList()
            ..sort((a, b) => a.position.compareTo(b.position)))
        : <Episode>[];
    return EpisodeList(currentEpisodeId: _intOrNull(raw['currentEpisodeId']), items: items);
  }
}

/// `episode_changed` (and the episode fields of `source_changed`): the room
/// switched to another episode.
class EpisodeChange {
  const EpisodeChange({
    required this.episodeId,
    required this.title,
    this.videoFilename,
    this.subtitleFilename,
    this.currentTime = 0,
  });

  final int episodeId;
  final String title;
  final String? videoFilename;
  final String? subtitleFilename;
  final double currentTime;

  static EpisodeChange? fromJson(Map<String, dynamic> json) {
    final id = _intOrNull(json['episodeId']);
    if (id == null) return null;
    return EpisodeChange(
      episodeId: id,
      title: (json['title'] ?? '').toString(),
      videoFilename: _str(json['videoFilename']),
      subtitleFilename: _str(json['subtitleFilename']),
      currentTime: (json['currentTime'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// A recorded chat message or reaction, replayed at its [videoTime].
class ReplayEvent {
  const ReplayEvent({
    required this.id,
    required this.name,
    required this.isChat,
    required this.body,
    required this.videoTime,
  });

  final int id;
  final String name;

  /// True for a chat message ([body] = text); false for a reaction ([body] =
  /// emoji).
  final bool isChat;
  final String body;
  final double videoTime;

  static ReplayEvent? fromJson(Map<String, dynamic> json) {
    final id = _intOrNull(json['id']);
    final t = json['videoTime'];
    final body = (json['body'] ?? '').toString();
    if (id == null || t is! num || body.isEmpty) return null;
    return ReplayEvent(
      id: id,
      name: (json['name'] ?? '').toString(),
      isChat: json['kind'] == 'chat',
      body: body,
      videoTime: t.toDouble(),
    );
  }
}

/// An "add episode" transfer in progress: a file upload or a server-side link
/// download. [progress] is 0..1, or null while unknown.
class EpisodeTask extends Equatable {
  const EpisodeTask({required this.title, required this.isLink, this.progress});

  final String title;
  final bool isLink;
  final double? progress;

  @override
  List<Object?> get props => [title, isLink, progress];
}
