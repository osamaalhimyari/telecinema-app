import 'package:dartz/dartz.dart';

import '/core/errors/exceptions.dart';
import '/core/errors/failures.dart';
import '/core/localization/translation_keys.dart';
import '../../domain/entities/emoji_catalog.dart';
import '../../domain/repositories/emoji_repository.dart';
import '../datasources/emoji_local_datasource.dart';
import '../datasources/emoji_remote_datasource.dart';

/// Cache-through implementation: every successful fetch is persisted before it
/// is handed back, so the next launch starts from disk. Mirrors the failure
/// mapping in `AppUpdateRepositoryImpl`.
class EmojiRepositoryImpl implements EmojiRepository {
  EmojiRepositoryImpl(this._remote, this._local);

  final EmojiRemoteDataSource _remote;
  final EmojiLocalDataSource _local;

  @override
  EmojiCatalog? cached() => _local.read();

  @override
  Future<Either<Failure, EmojiCatalog?>> refresh({String? knownRevision}) async {
    try {
      final catalog = await _remote.fetch(knownRevision: knownRevision);
      if (catalog == null) return const Right(null); // unchanged
      await _local.write(catalog);
      return Right(catalog);
    } on ServerException catch (e) {
      return Left(_map(e));
    } catch (_) {
      return const Left(UnknownFailure(TranslationKeys.errorUnknown));
    }
  }

  Failure _map(ServerException e) {
    if (e.message == 'empty_catalog') {
      return const ServerFailure(TranslationKeys.errorUnknown);
    }
    if (e.statusCode == 404) return const NotFoundFailure(TranslationKeys.errorNotFound);
    // Otherwise `message` is already a stable transport key (error_timeout…).
    return ServerFailure(e.message);
  }
}
