import 'package:dartz/dartz.dart';

import '/core/UseCase/usecase.dart';
import '/core/errors/failures.dart';
import '../entities/room_share.dart';
import '../repositories/rooms_repository.dart';

/// The room preview behind a copy-room link (`GET /api/rooms/shared/:token`).
class GetSharedRoomUseCase implements UseCase<SharedRoomPreview, String> {
  GetSharedRoomUseCase(this._repository);
  final RoomsRepository _repository;

  @override
  Future<Either<Failure, SharedRoomPreview>> call(String token) =>
      _repository.getSharedRoom(token);
}
