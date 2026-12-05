import 'package:dartz/dartz.dart';

import '/core/UseCase/usecase.dart';
import '/core/errors/failures.dart';
import '../entities/room_share.dart';
import '../repositories/rooms_repository.dart';

/// Creates a "share a copy" link for a room (`POST /api/rooms/:slug/share-link`).
class CreateShareLinkUseCase implements UseCase<RoomShareLink, String> {
  CreateShareLinkUseCase(this._repository);
  final RoomsRepository _repository;

  @override
  Future<Either<Failure, RoomShareLink>> call(String slug) => _repository.createShareLink(slug);
}
