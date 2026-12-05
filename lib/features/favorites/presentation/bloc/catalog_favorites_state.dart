import 'package:equatable/equatable.dart';

import '../../../browse/domain/entities/catalog_item.dart';
import '../../domain/entities/favorite_entry.dart';

enum CatalogFavoritesStatus { initial, loading, success, failure }

/// Saved titles of every group the signed-in user belongs to. A title saved in
/// two groups is two [entries] but one row in [items].
class CatalogFavoritesState extends Equatable {
  const CatalogFavoritesState({
    this.status = CatalogFavoritesStatus.initial,
    this.entries = const [],
    this.errorKey,
  });

  final CatalogFavoritesStatus status;

  /// One per (group, title), most-recently saved first.
  final List<FavoriteEntry> entries;

  final String? errorKey;

  /// Distinct titles across all groups, most-recently saved first.
  List<CatalogItem> get items {
    final seen = <String>{};
    return [
      for (final e in entries)
        if (seen.add(e.item.id)) e.item,
    ];
  }

  /// Titles saved in one group.
  List<CatalogItem> itemsInGroup(int groupId) => [
    for (final e in entries)
      if (e.groupId == groupId) e.item,
  ];

  /// IMDB ids of every saved title — drives the heart's filled/outline state.
  Set<String> get ids => entries.map((e) => e.item.id).toSet();

  /// Saved in at least one of my groups.
  bool isFavorite(String id) => entries.any((e) => e.item.id == id);

  bool isFavoriteIn(String id, int groupId) =>
      entries.any((e) => e.item.id == id && e.groupId == groupId);

  /// The groups a title is saved in.
  Set<int> groupIdsOf(String id) => {
    for (final e in entries)
      if (e.item.id == id && e.groupId != null) e.groupId!,
  };

  CatalogFavoritesState copyWith({
    CatalogFavoritesStatus? status,
    List<FavoriteEntry>? entries,
    String? errorKey,
    bool clearError = false,
  }) {
    return CatalogFavoritesState(
      status: status ?? this.status,
      entries: entries ?? this.entries,
      errorKey: clearError ? null : (errorKey ?? this.errorKey),
    );
  }

  @override
  List<Object?> get props => [status, entries, errorKey];
}
