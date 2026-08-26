import 'dart:convert';
import 'dart:io';

import 'package:dartz/dartz.dart';
import 'package:flutter/foundation.dart';

import '/core/errors/exceptions.dart';
import '/core/errors/failures.dart';
import '/core/localization/translation_keys.dart';
import '/logic/storage/key_value_storage.dart';
import '/logic/storage/shared_prefs_storage.dart';
import '../../domain/entities/sound_meme.dart';
import '../../domain/repositories/meme_repository.dart';
import '../datasources/meme_remote_datasource.dart';
import '../meme_file_store.dart';
import '../models/sound_meme_model.dart';

/// Cache-through implementation. The *list* lives in key-value storage (it is
/// small and read on every launch); the *audio* lives in [MemeFileStore]. The
/// two are deliberately independent: clearing the audio cache leaves the board
/// fully populated, and a clip simply re-downloads the next time it is pressed.
class MemeRepositoryImpl implements MemeRepository {
  MemeRepositoryImpl(this._remote, this._store, this._storage);

  final MemeRemoteDataSource _remote;
  final MemeFileStore _store;
  final KeyValueStorage _storage;

  @override
  MemeLibrary? cached() {
    final raw = _storage.getString(StorageKeys.memeLibrary);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return SoundMemeModel.libraryFromJson(decoded);
    } catch (e) {
      debugPrint('meme library cache unreadable, discarding: $e');
      return null;
    }
  }

  @override
  Future<Either<Failure, MemeLibrary?>> refresh({String? knownRevision}) async {
    try {
      final library = await _remote.fetch(knownRevision: knownRevision);
      if (library == null) return const Right(null); // unchanged

      await _write(library);
      // Drop audio for clips an admin has removed, so the cache can't grow with
      // files nothing references any more.
      await _store.pruneTo({for (final m in library.memes) m.filename});
      return Right(library);
    } on ServerException catch (e) {
      return Left(_map(e));
    } catch (_) {
      return const Left(UnknownFailure(TranslationKeys.errorUnknown));
    }
  }

  @override
  Future<Either<Failure, SoundMeme>> upload({
    required String filePath,
    required String name,
    required int durationMs,
    String? uploaderName,
  }) async {
    try {
      final meme = await _remote.upload(
        filePath: filePath,
        name: name,
        durationMs: durationMs,
        uploaderName: uploaderName,
      );

      // The uploader already has the audio — copy it straight into the cache
      // under the server's content-addressed name instead of downloading back
      // the bytes it just sent.
      try {
        final target = await _store.pathFor(meme);
        if (!_store.has(meme)) {
          await File(filePath).copy(target);
          _store.markPresent(meme);
        }
      } catch (e) {
        debugPrint('meme local copy failed (will download on demand): $e');
      }

      return Right(meme);
    } on ServerException catch (e) {
      return Left(_map(e));
    } catch (_) {
      return const Left(UnknownFailure(TranslationKeys.errorUnknown));
    }
  }

  @override
  Future<String?> ensureLocal(SoundMeme meme) async {
    final path = await _store.pathFor(meme);
    if (_store.has(meme) && await File(path).exists()) return path;

    try {
      await _remote.download(meme, path);
      _store.markPresent(meme);
      return path;
    } catch (e) {
      debugPrint('meme ${meme.id} download failed: $e');
      return null;
    }
  }

  @override
  bool isCached(SoundMeme meme) => _store.has(meme);

  @override
  Future<int> cachedBytes() => _store.cachedBytes();

  @override
  int get cachedCount => _store.cachedCount;

  @override
  Future<void> clearCache() => _store.clear();

  Future<void> _write(MemeLibrary library) async {
    try {
      await _storage.setString(
        StorageKeys.memeLibrary,
        jsonEncode(SoundMemeModel.libraryToJson(library)),
      );
    } catch (e) {
      // Caching the list is an optimization; failing to persist must not fail
      // the refresh.
      debugPrint('meme library cache write failed: $e');
    }
  }

  Failure _map(ServerException e) {
    switch (e.message) {
      case 'meme_too_long':
        return const ServerFailure(TranslationKeys.memeTooLong);
      case 'meme_upload_failed':
      case 'meme_save_failed':
        return const ServerFailure(TranslationKeys.memeUploadFailed);
    }
    if (e.statusCode == 404) return const NotFoundFailure(TranslationKeys.errorNotFound);
    if (e.statusCode == 422) return const ServerFailure(TranslationKeys.memeTooLong);
    // Otherwise `message` is already a stable transport key (error_timeout…).
    return ServerFailure(e.message);
  }
}
