import 'package:dartz/dartz.dart';

import '/core/UseCase/usecase.dart';
import '/core/errors/failures.dart';
import '../entities/room.dart';
import '../repositories/rooms_repository.dart';

/// Copies a shared room into one of the user's groups
/// (`POST /api/rooms/shared/:token/copy`). Returns the new room.
class CopySharedRoomUseCase implements UseCase<Room, CopySharedRoomParams> {
  CopySharedRoomUseCase(this._repository);
  final RoomsRepository _repository;

  @override
  Future<Either<Failure, Room>> call(CopySharedRoomParams params) =>
      _repository.copySharedRoom(params.token, params.groupId);
}

class CopySharedRoomParams {
  const CopySharedRoomParams({required this.token, required this.groupId});
  final String token;
  final int groupId;
}
