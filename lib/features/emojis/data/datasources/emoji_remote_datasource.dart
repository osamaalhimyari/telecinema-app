import '/core/errors/exceptions.dart';
import '/core/network/api_client.dart';
import '../../domain/entities/emoji_catalog.dart';
import '../models/emoji_catalog_model.dart';

abstract class EmojiRemoteDataSource {
  /// Fetches the catalogue. Returns null when the server confirms
  /// [knownRevision] is still current, meaning the caller should keep its cache.
  Future<EmojiCatalog?> fetch({String? knownRevision});
}

class EmojiRemoteDataSourceImpl implements EmojiRemoteDataSource {
  EmojiRemoteDataSourceImpl(this._client);

  final ApiClient _client;

  @override
  Future<EmojiCatalog?> fetch({String? knownRevision}) async {
    final res = await _client.get(
      '/emojis',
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

    final catalog = EmojiCatalogModel.fromJson(data);
    // An empty catalogue would wipe the palette. Treat it as a bad response and
    // keep whatever the client already had.
    if (catalog.isEmpty) throw const ServerException('empty_catalog');
    return catalog;
  }
}
