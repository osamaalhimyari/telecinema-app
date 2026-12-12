/// A new episode / movie release of a title favorited in one of my groups,
/// found by the server's 2-hour check (`GET /api/releases`).
class ReleaseAlert {
  const ReleaseAlert({
    required this.id,
    required this.mediaId,
    required this.mediaType,
    required this.title,
    required this.itemKey,
    required this.createdAt,
    this.itemName,
    this.image,
    this.releasedAt,
  });

  final int id;
  final String mediaId;

  /// `movie` or `series`.
  final String mediaType;
  final String title;

  /// `S01E05` for an episode; `released` / `digital` for a movie.
  final String itemKey;
  final String? itemName;
  final String? image;
  final DateTime? releasedAt;
  final DateTime createdAt;

  bool get isSeries => mediaType == 'series';

  factory ReleaseAlert.fromJson(Map<String, dynamic> j) => ReleaseAlert(
    id: (j['id'] as num?)?.toInt() ?? 0,
    mediaId: (j['mediaId'] ?? '').toString(),
    mediaType: (j['mediaType'] ?? 'movie').toString(),
    title: (j['title'] ?? '').toString(),
    itemKey: (j['itemKey'] ?? '').toString(),
    itemName: j['itemName']?.toString(),
    image: j['image']?.toString(),
    releasedAt: DateTime.tryParse((j['releasedAt'] ?? '').toString())?.toLocal(),
    createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString())?.toLocal() ?? DateTime.now(),
  );
}
