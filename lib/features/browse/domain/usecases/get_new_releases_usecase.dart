import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';

import '/core/UseCase/usecase.dart';
import '/core/errors/failures.dart';
import '../entities/catalog_item.dart';
import '../repositories/browse_repository.dart';

class NewReleasesParams extends Equatable {
  const NewReleasesParams({required this.type, required this.year, this.skip = 0});
  final String type;
  final int year;
  final int skip;

  @override
  List<Object?> get props => [type, year, skip];
}

/// A page of Cinemeta's `year` ("New") catalogue: titles released in [year].
class GetNewReleasesUseCase implements UseCase<List<CatalogItem>, NewReleasesParams> {
  GetNewReleasesUseCase(this._repository);
  final BrowseRepository _repository;

  @override
  Future<Either<Failure, List<CatalogItem>>> call(NewReleasesParams params) =>
      _repository.newReleases(type: params.type, year: params.year, skip: params.skip);
}
