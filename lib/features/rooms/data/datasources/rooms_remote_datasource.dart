import 'package:dio/dio.dart';

import '/core/errors/exceptions.dart';
import '/core/network/api_client.dart';
import '../../domain/entities/create_room_params.dart';
import '../../domain/entities/download_progress.dart';
import '../../domain/entities/room_share.dart';
import '../../domain/entities/room_type.dart';
import '../models/room_model.dart';

/// Reads/writes the room catalogue over the JSON API (`/api/rooms…`).
/// Throws [ServerException]; the repository turns those into [Failure]s.
abstract class RoomsRemoteDataSource {
  Future<List<RoomModel>> fetchRooms({int? groupId});
  Future<void> moveRoom(String slug, int groupId);
  Future<RoomModel> fetchRoom(String slug);

  /// Creates a "share a copy" link for the room.
  Future<RoomShareLink> createShareLink(String slug);

  /// The preview behind a copy-room link. Throws `share_link_invalid`.
  Future<SharedRoomPreview> fetchSharedRoom(String token);

  /// Copies the shared room into [groupId] (one of the user's groups) and
  /// returns the new room.
  Future<RoomModel> copySharedRoom(String token, int groupId);

  /// Returns `true` when the password matches. Throws for transport errors.
  Future<bool> unlock(String slug, String password);

  /// Returns the created room, or — for the download flow — a `jobId` to poll.
  Future<({RoomModel? room, String? jobId})> create(
    CreateRoomParams params, {
    void Function(int sent, int total)? onUploadProgress,
    CancelToken? cancelToken,
  });

  Future<DownloadProgress> downloadProgress(String jobId);

  /// Adds the first video to an `empty` room (host only). [body] is
  /// `{roomType, videoUrl | magnet, streamSource?, streamRef?}`. Returns a
  /// `jobId` to poll for downloads / torrents, else null (ready now).
  Future<String?> setSource(String slug, Map<String, dynamic> body);

  /// A `stream` room's link failed: asks the server for a fresh one. True when
  /// it changed (every viewer then gets `room_video_ready`).
  Future<bool> refreshStream(String slug);

  Future<void> delete(String slug, {String? password});
  Future<String> uploadSubtitle(String slug, String filePath);

  /// Uploads a chat voice clip (the server stores it AND broadcasts the chat
  /// message to the room). Returns the stored filename. [clientId]/[durationMs]/
  /// [name] ride along so the broadcast message reconciles with the sender's
  /// optimistic bubble and shows the right length + author.
  Future<String> uploadVoice(
    String slug,
    String filePath, {
    String? clientId,
    int? durationMs,
    String? name,
  });
}

class RoomsRemoteDataSourceImpl implements RoomsRemoteDataSource {
  RoomsRemoteDataSourceImpl(this._client);

  final ApiClient _client;

  @override
  Future<List<RoomModel>> fetchRooms({int? groupId}) async {
    final res = await _client.get(
      '/rooms',
      queryParameters: groupId == null ? null : {'groupId': groupId},
    );
    if (!res.success) throw ServerException(res.message ?? 'rooms_fetch_failed');
    final data = res.data;
    final list = data is Map<String, dynamic> ? data['rooms'] : data;
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((m) => RoomModel.fromJson(Map<String, dynamic>.from(m)))
        .toList(growable: false);
  }

  @override
  Future<void> moveRoom(String slug, int groupId) async {
    final res = await _client.patch('/rooms/$slug', data: {'groupId': groupId});
    if (!res.success) throw ServerException(res.message ?? 'error_request_failed');
  }

  @override
  Future<RoomModel> fetchRoom(String slug) async {
    final res = await _client.get('/rooms/$slug');
    if (!res.success) throw ServerException(res.message ?? 'room_not_found');
    final data = res.data;
    final map = (data is Map<String, dynamic> && data['room'] is Map)
        ? Map<String, dynamic>.from(data['room'] as Map)
        : Map<String, dynamic>.from(data as Map);
    return RoomModel.fromJson(map);
  }

  @override
  Future<RoomShareLink> createShareLink(String slug) async {
    final res = await _client.post('/rooms/$slug/share-link');
    if (!res.success) throw ServerException(res.message ?? 'error_request_failed');
    final data = res.data is Map ? res.data as Map : const {};
    final token = data['token']?.toString() ?? '';
    final url = data['url']?.toString() ?? '';
    if (token.isEmpty || url.isEmpty) throw const ServerException('error_request_failed');
    return RoomShareLink(token: token, url: url);
  }

  @override
  Future<SharedRoomPreview> fetchSharedRoom(String token) async {
    final res = await _client.get('/rooms/shared/${Uri.encodeComponent(token)}');
    if (!res.success) throw ServerException(res.message ?? 'share_link_invalid');
    final data = res.data;
    final raw = data is Map && data['room'] is Map ? data['room'] : data;
    if (raw is! Map) throw const ServerException('share_link_invalid');
    String? str(dynamic v) {
      final s = v?.toString() ?? '';
      return s.isEmpty ? null : s;
    }

    return SharedRoomPreview(
      name: (raw['name'] ?? '').toString(),
      roomType: RoomType.fromString(raw['roomType']?.toString()),
      thumbnailFilename: str(raw['thumbnailFilename']),
      category: str(raw['category']),
    );
  }

  @override
  Future<RoomModel> copySharedRoom(String token, int groupId) async {
    final res = await _client.post(
      '/rooms/shared/${Uri.encodeComponent(token)}/copy',
      data: {'groupId': groupId},
    );
    if (!res.success) throw ServerException(res.message ?? 'error_request_failed');
    return _roomFrom(res.data);
  }

  @override
  Future<bool> unlock(String slug, String password) async {
    try {
      final res = await _client.post('/rooms/$slug/unlock', data: {'password': password});
      return res.success;
    } on ServerException catch (e) {
      // 403 here is a wrong password, not a transport failure.
      if (e.statusCode == 403) return false;
      rethrow;
    }
  }

  @override
  Future<({RoomModel? room, String? jobId})> create(
    CreateRoomParams params, {
    void Function(int sent, int total)? onUploadProgress,
    CancelToken? cancelToken,
  }) async {
    final type = switch (params.type) {
      RoomType.external => 'external',
      RoomType.download => 'download',
      RoomType.torrent => 'torrent',
      RoomType.youtube => 'youtube',
      // The UI submits a Telegram room as a `download` (the t.me link goes in
      // videoUrl and the server resolves it), so this branch is never actually
      // reached — mapped to `download` to stay safe and keep the switch total.
      RoomType.telegram => 'download',
      // Live-TV: the packed stream string travels in `videoUrl` and the server
      // stores it verbatim as the room's `externalUrl`.
      RoomType.tv => 'tv',
      RoomType.local => 'local',
      RoomType.upload => 'upload',
      RoomType.empty => 'empty',
      RoomType.stream => 'stream',
    };

    // Multipart is used for a real file upload: always for `upload`, and for a
    // `local` room only when the creator opted to also upload the file so
    // others can stream it. A plain `local` room sends no file at all.
    final useMultipart =
        params.type == RoomType.upload ||
        (params.type == RoomType.local && params.uploadToServer);

    // Adding the video to an existing empty room uses the same body.
    final path = params.targetSlug == null ? '/rooms' : '/rooms/${Uri.encodeComponent(params.targetSlug!)}/source';

    if (useMultipart) {
      final form = FormData.fromMap({
        'name': params.name,
        'roomType': type,
        'groupId': params.groupId,
        if (params.password != null && params.password!.isNotEmpty) 'password': params.password,
        if (params.category != null && params.category!.isNotEmpty) 'category': params.category,
        if (params.imdbId != null && params.imdbId!.isNotEmpty) 'imdbId': params.imdbId,
        if (params.thumbnail != null && params.thumbnail!.isNotEmpty) 'thumbnail': params.thumbnail,
        if (params.reactions != null) 'reactions': _encodeReactions(params.reactions!),
        'video': await MultipartFile.fromFile(params.localVideoPath!),
      });
      final res = await _client.postMultipart(
        path,
        data: form,
        onSendProgress: onUploadProgress,
        cancelToken: cancelToken,
      );
      if (!res.success) throw ServerException(res.message ?? 'room_create_failed');
      return (room: _roomFrom(res.data), jobId: null);
    }

    final res = await _client.post(path, data: {
      'name': params.name,
      'roomType': type,
      'groupId': params.groupId,
      if (params.password != null && params.password!.isNotEmpty) 'password': params.password,
      if (params.externalUrl != null) 'externalUrl': params.externalUrl,
      if (params.videoUrl != null) 'videoUrl': params.videoUrl,
      // Present only for a YouTube download whose video+audio were resolved
      // on-device; the server downloads both and muxes them.
      if (params.audioUrl != null) 'audioUrl': params.audioUrl,
      if (params.magnet != null) 'magnet': params.magnet,
      if (params.category != null && params.category!.isNotEmpty) 'category': params.category,
      if (params.imdbId != null && params.imdbId!.isNotEmpty) 'imdbId': params.imdbId,
      if (params.maxHeight != null) 'maxHeight': params.maxHeight,
      if (params.thumbnail != null && params.thumbnail!.isNotEmpty) 'thumbnail': params.thumbnail,
      if (params.reactions != null) 'reactions': _encodeReactions(params.reactions!),
      if (params.streamSource != null) 'streamSource': params.streamSource,
      if (params.streamRef != null) 'streamRef': params.streamRef,
      if (params.videoMode != null) 'videoMode': params.videoMode,
    });
    if (!res.success) throw ServerException(res.message ?? 'room_create_failed');

    final data = res.data;
    if (data is Map<String, dynamic> && data['jobId'] != null) {
      return (room: null, jobId: data['jobId'].toString());
    }
    return (room: _roomFrom(data), jobId: null);
  }

  @override
  Future<String?> setSource(String slug, Map<String, dynamic> body) async {
    final res = await _client.post('/rooms/${Uri.encodeComponent(slug)}/source', data: body);
    if (!res.success) throw ServerException(res.message ?? 'room_create_failed');
    final data = res.data;
    if (data is Map && data['jobId'] != null) return data['jobId'].toString();
    return null;
  }

  @override
  Future<bool> refreshStream(String slug) async {
    final res = await _client.post('/rooms/${Uri.encodeComponent(slug)}/stream/refresh');
    if (!res.success) return false;
    final data = res.data;
    return data is Map && data['changed'] == true;
  }

  @override
  Future<DownloadProgress> downloadProgress(String jobId) async {
    final res = await _client.get('/rooms/download/$jobId');
    if (!res.success) throw ServerException(res.message ?? 'download_not_found');
    final m = Map<String, dynamic>.from(res.data as Map);
    return DownloadProgress(
      status: DownloadProgress.statusFromString(m['status']?.toString()),
      percent: m['percent'] is num ? (m['percent'] as num).toInt() : null,
      bytesDownloaded: m['bytesDownloaded'] is num ? (m['bytesDownloaded'] as num).toInt() : 0,
      totalBytes: m['totalBytes'] is num ? (m['totalBytes'] as num).toInt() : null,
      error: m['error']?.toString(),
      slug: m['slug']?.toString(),
      episodeId: m['episodeId'] is num
          ? (m['episodeId'] as num).toInt()
          : int.tryParse('${m['episodeId'] ?? ''}'),
    );
  }

  @override
  Future<void> delete(String slug, {String? password}) async {
    final res = await _client.delete(
      '/rooms/$slug',
      data: {'password': ?password},
    );
    if (!res.success) throw ServerException(res.message ?? 'room_delete_failed');
  }

  @override
  Future<String> uploadSubtitle(String slug, String filePath) async {
    final form = FormData.fromMap({'subtitle': await MultipartFile.fromFile(filePath)});
    final res = await _client.postMultipart('/rooms/$slug/subtitle', data: form);
    if (!res.success) throw ServerException(res.message ?? 'subtitle_upload_failed');
    final data = res.data;
    return (data is Map && data['filename'] != null) ? data['filename'].toString() : '';
  }

  @override
  Future<String> uploadVoice(
    String slug,
    String filePath, {
    String? clientId,
    int? durationMs,
    String? name,
  }) async {
    // The clip rides the multipart body; its metadata (sender name, length,
    // client nonce) goes on the query string instead of as form fields. The
    // server reads all three with `request.input(...)` either way, but query
    // params are parsed independently of the multipart stream — so the name
    // never gets dropped (which showed received clips as an empty "Anonymous"
    // message) and the duration always arrives (so it renders as a voice clip).
    final query = <String, String>{
      if (clientId != null && clientId.isNotEmpty) 'clientId': clientId,
      if (durationMs != null) 'durationMs': durationMs.toString(),
      if (name != null && name.isNotEmpty) 'name': name,
    };
    final form = FormData.fromMap({
      'voice': await MultipartFile.fromFile(filePath),
    });
    final res = await _client.postMultipart(
      '/rooms/$slug/voice',
      data: form,
      queryParameters: query.isEmpty ? null : query,
    );
    if (!res.success) throw ServerException(res.message ?? 'voice_upload_failed');
    final data = res.data;
    return (data is Map && data['filename'] != null) ? data['filename'].toString() : '';
  }

  RoomModel _roomFrom(dynamic data) {
    final map = (data is Map<String, dynamic> && data['room'] is Map)
        ? Map<String, dynamic>.from(data['room'] as Map)
        : Map<String, dynamic>.from(data as Map);
    return RoomModel.fromJson(map);
  }

  String _encodeReactions(List<String> reactions) =>
      '[${reactions.map((e) => '"$e"').join(',')}]';
}
