import 'package:dio/dio.dart';

import '/core/auth/auth_session.dart';
import '/core/config/app_config.dart';
import '/core/errors/exceptions.dart';
import '/core/network/api_client.dart';
import '../../domain/entities/sound_meme.dart';
import '../models/sound_meme_model.dart';

abstract class MemeRemoteDataSource {
  /// The library. Returns null when the server confirms [knownRevision] is still
  /// current, meaning the caller should keep what it has.
  Future<MemeLibrary?> fetch({String? knownRevision});

  /// Uploads a clip and returns the stored row. The server dedupes on content,
  /// so uploading a sound someone already added returns the existing clip.
  Future<SoundMeme> upload({
    required String filePath,
    required String name,
    required int durationMs,
    String? uploaderName,
  });

  /// Downloads a clip's audio to [savePath].
  Future<void> download(SoundMeme meme, String savePath);
}

class MemeRemoteDataSourceImpl implements MemeRemoteDataSource {
  MemeRemoteDataSourceImpl(this._client);

  final ApiClient _client;

  /// A bare Dio for the binary clip download — separate from the JSON
  /// [ApiClient] (different content type, absolute URL). Mirrors the in-app
  /// updater's APK downloader.
  final Dio _fileDio = Dio();

  @override
  Future<MemeLibrary?> fetch({String? knownRevision}) async {
    final res = await _client.get(
      '/memes',
      queryParameters: {
        if (knownRevision != null && knownRevision.isNotEmpty) 'revision': knownRevision,
      },
    );
    if (!res.success) {
      throw ServerException(res.message ?? 'error_unknown', statusCode: res.statusCode);
    }

    final data = res.data is Map<String, dynamic>
        ? res.data as Map<String, dynamic>
        : <String, dynamic>{};

    // `changed: false` is the cheap path — the body carries no rows.
    if (data['changed'] == false) return null;
    return SoundMemeModel.libraryFromJson(data);
  }

  @override
  Future<SoundMeme> upload({
    required String filePath,
    required String name,
    required int durationMs,
    String? uploaderName,
  }) async {
    final form = FormData.fromMap({
      'meme': await MultipartFile.fromFile(filePath),
      'name': name,
      'durationMs': durationMs,
      if (uploaderName != null && uploaderName.isNotEmpty) 'uploaderName': uploaderName,
    });

    final res = await _client.postMultipart('/memes', data: form);
    if (!res.success) {
      throw ServerException(res.message ?? 'error_unknown', statusCode: res.statusCode);
    }

    final data = res.data is Map<String, dynamic>
        ? res.data as Map<String, dynamic>
        : <String, dynamic>{};
    final raw = data['meme'];
    final meme = raw is Map ? SoundMemeModel.memeFromJson(Map<String, dynamic>.from(raw)) : null;
    if (meme == null) throw const ServerException('meme_upload_failed');
    return meme;
  }

  @override
  Future<void> download(SoundMeme meme, String savePath) async {
    try {
      final url = AppConfig.memeUrl(meme.downloadPath);
      await _fileDio.download(
        url,
        savePath,
        deleteOnError: true,
        // The clip route sits behind the API token like the rest of /api.
        options: Options(headers: AuthSession.headersFor(url)),
      );
    } on DioException catch (e) {
      throw ServerException('meme_download_failed', cause: e);
    }
  }
}
