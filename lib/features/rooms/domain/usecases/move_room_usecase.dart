import 'package:dartz/dartz.dart';

import '/core/UseCase/usecase.dart';
import '/core/errors/failures.dart';
import '../repositories/rooms_repository.dart';

/// Moves a room to another of the user's groups (`PATCH /api/rooms/:slug`).
/// The server checks the caller is the room creator or the group owner.
class MoveRoomUseCase implements UseCase<Unit, MoveRoomParams> {
  MoveRoomUseCase(this._repository);
  final RoomsRepository _repository;

  @override
  Future<Either<Failure, Unit>> call(MoveRoomParams params) =>
      _repository.moveRoom(params.slug, params.groupId);
}

class MoveRoomParams {
  const MoveRoomParams({required this.slug, required this.groupId});
  final String slug;
  final int groupId;
}
