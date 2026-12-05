import 'package:dartz/dartz.dart';

import '/core/UseCase/usecase.dart';
import '/core/errors/failures.dart';
import '../entities/room.dart';
import '../repositories/rooms_repository.dart';

/// Lists rooms the signed-in user may see — all their groups' rooms, or only
/// one group's when [GetRoomsParams.groupId] is set.
class GetRoomsUseCase implements UseCase<List<Room>, GetRoomsParams> {
  GetRoomsUseCase(this._repository);
  final RoomsRepository _repository;

  @override
  Future<Either<Failure, List<Room>>> call(GetRoomsParams params) =>
      _repository.getRooms(groupId: params.groupId);
}

class GetRoomsParams {
  const GetRoomsParams({this.groupId});
  final int? groupId;
}
