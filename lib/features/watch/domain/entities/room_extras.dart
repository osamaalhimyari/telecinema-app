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

/// `room_host`: whether only the hosts may control playback, and who they are.
class RoomHostInfo extends Equatable {
  const RoomHostInfo({required this.hostOnly, required this.hostUserIds});

  final bool hostOnly;
  final List<int> hostUserIds;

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
    );
  }

  @override
  List<Object?> get props => [hostOnly, hostUserIds];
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

enum RsvpAnswer { coming, later }

/// One member's answer to "who's coming" for a scheduled room.
class RsvpItem extends Equatable {
  const RsvpItem({required this.userId, required this.name, this.avatarUrl, required this.answer});

  final int userId;
  final String name;
  final String? avatarUrl;
  final RsvpAnswer answer;

  static RsvpItem? fromJson(Map<String, dynamic> json) {
    final raw = json['userId'];
    final uid = raw is num ? raw.toInt() : int.tryParse('$raw');
    final answer = switch (json['answer']) {
      'coming' => RsvpAnswer.coming,
      'later' => RsvpAnswer.later,
      _ => null,
    };
    if (uid == null || answer == null) return null;
    return RsvpItem(
      userId: uid,
      name: (json['name'] ?? '').toString(),
      avatarUrl: _str(json['avatarUrl']),
      answer: answer,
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
  List<Object?> get props => [userId, name, avatarUrl, answer];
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
