import 'package:dartz/dartz.dart';

import '/core/errors/failures.dart';
import '../entities/emoji_catalog.dart';

/// Reads the reaction catalogue: the on-device cache first, the server second.
abstract class EmojiRepository {
  /// The cached catalogue, read synchronously so the palette is ready before the
  /// first frame. Null when nothing has been stored yet.
  EmojiCatalog? cached();

  /// Re-fetches from the server, replaying [knownRevision] so an unchanged
  /// catalogue costs a near-empty response.
  ///
  /// `Right(null)` means "unchanged — keep what you have"; `Right(catalog)` is a
  /// new catalogue, already written to the cache.
  Future<Either<Failure, EmojiCatalog?>> refresh({String? knownRevision});
}
