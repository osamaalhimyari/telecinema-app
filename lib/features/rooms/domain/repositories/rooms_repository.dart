import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart' show CancelToken;

import '/core/errors/failures.dart';
import '../entities/create_room_params.dart';
import '../entities/download_progress.dart';
import '../entities/room.dart';
import '../entities/room_share.dart';

abstract class RoomsRepository {
  Future<Either<Failure, List<Room>>> getRooms({int? groupId});

  Future<Either<Failure, Room>> getRoom(String slug);

  /// `true` when the password matches (room unlocked), `false` when it does
  /// not. Network/server problems still surface as a [Failure].
  Future<Either<Failure, bool>> unlockRoom(String slug, String password);

  Future<Either<Failure, CreateRoomResult>> createRoom(
    CreateRoomParams params, {
    void Function(int sent, int total)? onUploadProgress,
    CancelToken? cancelToken,
  });

  Future<Either<Failure, DownloadProgress>> downloadProgress(String jobId);

  Future<Either<Failure, Unit>> deleteRoom(String slug, {String? password});

  /// Moves the room to another group the user belongs to.
  Future<Either<Failure, Unit>> moveRoom(String slug, int groupId);

  /// Creates a "share a copy" link (`<host>/r/<token>`) for the room.
  Future<Either<Failure, RoomShareLink>> createShareLink(String slug);

  /// The room preview behind a copy-room link.
  Future<Either<Failure, SharedRoomPreview>> getSharedRoom(String token);

  /// Copies the shared room into one of the user's groups; returns the copy.
  Future<Either<Failure, Room>> copySharedRoom(String token, int groupId);

  /// Upload an SRT/VTT subtitle for an external room; returns the stored
  /// filename. The server also broadcasts `subtitle_changed` over the socket.
  Future<Either<Failure, String>> uploadSubtitle(String slug, String filePath);

  /// Upload a chat voice clip; returns the stored filename. The server stores
  /// the file and broadcasts the chat message to the room.
  Future<Either<Failure, String>> uploadVoice(
    String slug,
    String filePath, {
    String? clientId,
    int? durationMs,
    String? name,
  });
}
