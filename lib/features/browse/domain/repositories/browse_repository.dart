import 'package:dartz/dartz.dart';

import '/core/errors/failures.dart';
import '../entities/catalog_item.dart';
import '../entities/meta_detail.dart';
import '../entities/torrent_option.dart';

/// Contract for the Browse catalogue (Cinemeta) and torrent lookup (apibay).
/// Every method returns `Either<Failure, T>`, where a [Failure.message] is a
/// `TranslationKeys` constant — same functional-error contract as the rest of
/// the app.
abstract class BrowseRepository {
  /// A page of the `top` catalogue for [type] (`movie` / `series`), offset by
  /// [skip].
  Future<Either<Failure, List<CatalogItem>>> catalog({
    required String type,
    int skip = 0,
  });

  /// A page of the `year` ("New") catalogue for [type] and [year], offset by
  /// [skip].
  Future<Either<Failure, List<CatalogItem>>> newReleases({
    required String type,
    required int year,
    int skip = 0,
  });

  /// Title search within [type]'s catalogue.
  Future<Either<Failure, List<CatalogItem>>> search({
    required String type,
    required String query,
  });

  /// Full metadata for one title.
  Future<Either<Failure, MetaDetail>> detail({
    required String type,
    required String id,
  });

  /// Every video torrent for [imdbId], most-seeded first. An empty list means
  /// the swarm has nothing — a successful result, not a failure.
  Future<Either<Failure, List<TorrentOption>>> findTorrents({
    required String imdbId,
    required String title,
  });

  /// Free-text torrent search (e.g. a single `Show SxxExx`), most-seeded first.
  Future<Either<Failure, List<TorrentOption>>> searchTorrents({
    required String query,
  });
}
