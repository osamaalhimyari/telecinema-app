import 'package:dio/dio.dart';

import '/core/errors/exceptions.dart';
import '/core/network/api_client.dart';
import '../../domain/entities/room_extras.dart';

/// The room's HTTP extras: manager settings (host-only, scheduled time) and the
/// "who's coming" RSVP list. Throws [ServerException] on failure; callers read
/// [ServerException.serverMessage] for the server's error key
/// (`not_room_manager`, `time_out_of_range`, `invalid_time`).
class RoomExtrasRemoteDataSource {
  RoomExtrasRemoteDataSource(this._api);

  final ApiClient _api;

  /// `PATCH /rooms/:slug/settings`. Send [hostOnly] and/or [startsAt]; set
  /// [clearStartsAt] to remove the schedule. Returns the saved values.
  Future<({bool hostOnly, DateTime? startsAt})> updateSettings(
    String slug, {
    bool? hostOnly,
    DateTime? startsAt,
    bool clearStartsAt = false,
  }) async {
    final body = <String, dynamic>{
      'hostOnly': ?hostOnly,
      if (clearStartsAt)
        'startsAt': null
      else if (startsAt != null)
        // UTC with a `Z`, so the server never reads a local time as its own.
        'startsAt': startsAt.toUtc().toIso8601String(),
    };
    final res = await _api.patch('/rooms/$slug/settings', data: body);
    final data = res.data;
    if (!res.success || data is! Map) {
      throw ServerException(res.message ?? 'error_unknown', serverMessage: res.message);
    }
    return (
      hostOnly: data['hostOnly'] == true,
      startsAt: DateTime.tryParse(data['startsAt']?.toString() ?? '')?.toLocal(),
    );
  }

  // ---- Privileges (room creator only) --------------------------------------

  /// `GET /rooms/:slug/permissions`: "all members" and every member's set.
  Future<RoomPermissionsData> getPermissions(String slug) async {
    final res = await _api.get('/rooms/$slug/permissions');
    _check(res.success, res.message);
    return RoomPermissionsData.fromJson(res.data);
  }

  /// `PUT /rooms/:slug/permissions`. The server keeps only the members whose
  /// set differs from [all] and tells the room (`room_host`).
  Future<RoomPermissionsData> savePermissions(
    String slug, {
    required RoomActionSet all,
    required Map<int, RoomActionSet> users,
  }) async {
    final res = await _api.put(
      '/rooms/$slug/permissions',
      data: {
        'all': all.toJson(),
        'users': {for (final e in users.entries) '${e.key}': e.value.toJson()},
      },
    );
    _check(res.success, res.message);
    return RoomPermissionsData.fromJson(res.data);
  }

  /// `POST /rooms/:slug/transfer`: everyone in the room is asked to open the
  /// room [target] (same group, no password). Needs the `transfer` privilege.
  Future<void> transferRoom(String slug, String target) async {
    final res = await _api.post('/rooms/$slug/transfer', data: {'target': target});
    _check(res.success, res.message);
  }

  Future<List<RsvpItem>> getRsvp(String slug) async {
    final res = await _api.get('/rooms/$slug/rsvp');
    if (!res.success) {
      throw ServerException(res.message ?? 'error_unknown', serverMessage: res.message);
    }
    return RsvpItem.listFrom(res.data);
  }

  // ---- Series rooms (episodes) ---------------------------------------------

  Future<EpisodeList> getEpisodes(String slug) async {
    final res = await _api.get('/rooms/$slug/episodes');
    _check(res.success, res.message);
    return EpisodeList.fromJson(res.data);
  }

  /// Uploads a file as a new episode (multipart `video` + `title`). Returns the
  /// new episode's id when the server reports it.
  Future<int?> addEpisodeFile(
    String slug, {
    required String filePath,
    required String title,
    void Function(int sent, int total)? onSendProgress,
    CancelToken? cancelToken,
  }) async {
    final form = FormData.fromMap({
      'title': title,
      'video': await MultipartFile.fromFile(filePath),
    });
    final res = await _api.postMultipart(
      '/rooms/$slug/episodes',
      data: form,
      onSendProgress: onSendProgress,
      cancelToken: cancelToken,
    );
    _check(res.success, res.message);
    final data = res.data;
    final ep = data is Map ? data['episode'] : null;
    final id = ep is Map ? ep['id'] : null;
    return id is num ? id.toInt() : null;
  }

  /// Starts a server-side download of [videoUrl] as a new episode; returns the
  /// job id to poll on `GET /rooms/download/:jobId`.
  Future<String> addEpisodeLink(String slug, {required String title, required String videoUrl}) async {
    final res = await _api.post('/rooms/$slug/episodes', data: {'title': title, 'videoUrl': videoUrl});
    _check(res.success, res.message);
    final data = res.data;
    final job = data is Map ? data['jobId']?.toString() : null;
    if (job == null || job.isEmpty) throw const ServerException('error_unknown');
    return job;
  }

  Future<EpisodeList> updateEpisode(String slug, int id, {String? title, int? position}) async {
    final res = await _api.patch(
      '/rooms/$slug/episodes/$id',
      data: {'title': ?title, 'position': ?position},
    );
    _check(res.success, res.message);
    return EpisodeList.fromJson(res.data);
  }

  Future<EpisodeList> deleteEpisode(String slug, int id) async {
    final res = await _api.delete('/rooms/$slug/episodes/$id');
    _check(res.success, res.message);
    return EpisodeList.fromJson(res.data);
  }

  /// Deletes the room's video but keeps the room (host only). A series room
  /// deletes [episodeId] (default: the current one); the last video left makes
  /// the room empty.
  Future<void> deleteVideo(String slug, {int? episodeId}) async {
    final res = await _api.delete(
      '/rooms/$slug/video',
      queryParameters: episodeId == null ? null : {'episodeId': episodeId},
    );
    _check(res.success, res.message);
  }

  Future<EpisodeList> playEpisode(String slug, int id) async {
    final res = await _api.post('/rooms/$slug/episodes/$id/play');
    _check(res.success, res.message);
    return EpisodeList.fromJson(res.data);
  }

  // ---- Replay (recorded chat + reactions) ----------------------------------

  /// Recorded events of the current episode with `videoTime` in [from, to],
  /// ordered by time, at most 500 per call. Page with [afterId] (+ `from` =
  /// the last item's time).
  Future<List<ReplayEvent>> getEvents(String slug, {double from = 0, double? to, int? afterId}) async {
    final res = await _api.get(
      '/rooms/$slug/events',
      queryParameters: {
        // Unrounded: paging matches the last item's exact time.
        'from': from.toString(),
        if (to != null) 'to': to.toString(),
        'afterId': ?afterId,
      },
    );
    _check(res.success, res.message);
    final data = res.data;
    final items = data is Map ? data['items'] : null;
    if (items is! List) return const [];
    return items
        .whereType<Map>()
        .map((m) => ReplayEvent.fromJson(Map<String, dynamic>.from(m)))
        .whereType<ReplayEvent>()
        .toList(growable: false);
  }

  static void _check(bool success, String? message) {
    if (!success) throw ServerException(message ?? 'error_unknown', serverMessage: message);
  }

  /// [change]: `answer` (`'coming'` / `'later'` / `'declined'`, null to
  /// withdraw) and / or `note`. A missing field stays as it is.
  Future<List<RsvpItem>> setRsvp(String slug, Map<String, String?> change) async {
    final res = await _api.post('/rooms/$slug/rsvp', data: change);
    if (!res.success) {
      throw ServerException(res.message ?? 'error_unknown', serverMessage: res.message);
    }
    return RsvpItem.listFrom(res.data);
  }
}
