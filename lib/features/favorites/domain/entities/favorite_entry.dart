import 'package:equatable/equatable.dart';

import '../../../browse/domain/entities/catalog_item.dart';

/// One saved title in one group. The same title saved in two groups is two
/// entries (the server keys favorites by `(groupId, mediaId)`).
class FavoriteEntry extends Equatable {
  const FavoriteEntry({required this.item, this.groupId, this.userId});

  final CatalogItem item;

  /// The group it is saved in; null only for a legacy row the server still
  /// returns without a group.
  final int? groupId;

  /// Who saved it.
  final int? userId;

  @override
  List<Object?> get props => [item.id, groupId, userId];
}
