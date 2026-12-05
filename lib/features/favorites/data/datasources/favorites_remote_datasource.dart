import '/core/errors/exceptions.dart';
import '/core/network/api_client.dart';
import '../../../browse/domain/entities/catalog_item.dart';
import '../../domain/entities/favorite_entry.dart';

/// `/api/favorites` — saved movies/series, per group. `list()` returns the
/// favorites of every group the user belongs to (or one group with
/// [groupId]); `add`/`remove` act on one group only.
///
/// Throws [ServerException] with a stable error key on failure.
abstract class FavoritesRemoteDataSource {
  Future<List<FavoriteEntry>> list({int? groupId});
  Future<void> add(CatalogItem item, int groupId);
  Future<void> remove(String mediaId, int groupId);
}

class FavoritesRemoteDataSourceImpl implements FavoritesRemoteDataSource {
  FavoritesRemoteDataSourceImpl(this._client);

  final ApiClient _client;

  @override
  Future<List<FavoriteEntry>> list({int? groupId}) async {
    final res = await _client.get(
      '/favorites',
      queryParameters: groupId == null ? null : {'groupId': groupId},
    );
    if (!res.success) {
      throw ServerException(res.message ?? 'error_request_failed');
    }
    final data = res.data;
    final raw = data is Map<String, dynamic> ? data['favorites'] : data;
    if (raw is! List) return const [];
    final out = <FavoriteEntry>[];
    for (final row in raw.whereType<Map>()) {
      final media = row['media'];
      if (media is! Map) continue;
      final item = CatalogItem.fromJson(Map<String, dynamic>.from(media));
      if (item.id.isEmpty) continue;
      out.add(FavoriteEntry(item: item, groupId: _int(row['groupId']), userId: _int(row['userId'])));
    }
    return out;
  }

  @override
  Future<void> add(CatalogItem item, int groupId) async {
    final res = await _client.post(
      '/favorites',
      data: {
        'groupId': groupId,
        'mediaId': item.id,
        'mediaType': item.type,
        'media': item.toJson(),
      },
    );
    if (!res.success) {
      throw ServerException(res.message ?? 'error_request_failed');
    }
  }

  @override
  Future<void> remove(String mediaId, int groupId) async {
    final res = await _client.delete(
      '/favorites/$mediaId',
      queryParameters: {'groupId': groupId},
    );
    if (!res.success) {
      throw ServerException(res.message ?? 'error_request_failed');
    }
  }

  static int? _int(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString());
  }
}
