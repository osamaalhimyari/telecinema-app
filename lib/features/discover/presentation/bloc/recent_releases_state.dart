import 'package:equatable/equatable.dart';

import '/features/browse/domain/entities/catalog_item.dart';

enum RecentReleasesStatus { loading, success, failure }

/// Paging cursor of one Cinemeta `year` catalogue: a type (`movie` /
/// `series`) and a year, the offset in it, and whether it is used up.
class ReleaseCursor extends Equatable {
  const ReleaseCursor({required this.type, required this.year, this.skip = 0, this.done = false});

  final String type;
  final int year;
  final int skip;
  final bool done;

  static String keyOf(String type, int year) => '$type:$year';

  String get key => keyOf(type, year);

  ReleaseCursor copyWith({int? skip, bool? done}) =>
      ReleaseCursor(type: type, year: year, skip: skip ?? this.skip, done: done ?? this.done);

  @override
  List<Object?> get props => [type, year, skip, done];
}

class RecentReleasesState extends Equatable {
  const RecentReleasesState({
    this.status = RecentReleasesStatus.loading,
    this.items = const [],
    this.cursors = const {},
    this.loadingMore = false,
    this.errorKey,
  });

  final RecentReleasesStatus status;

  /// Every title loaded so far (movies and series), de-duplicated.
  final List<CatalogItem> items;
  final Map<String, ReleaseCursor> cursors;
  final bool loadingMore;
  final String? errorKey;

  bool get hasMore => cursors.values.any((c) => !c.done);

  /// Titles already released (dated today or earlier), newest first. Titles
  /// with no exact date or a future date are left out.
  List<CatalogItem> get visibleItems {
    final now = DateTime.now();
    final released = items.where((i) => i.released != null && !i.released!.isAfter(now)).toList()
      ..sort((a, b) => b.released!.compareTo(a.released!));
    return released;
  }

  RecentReleasesState copyWith({
    RecentReleasesStatus? status,
    List<CatalogItem>? items,
    Map<String, ReleaseCursor>? cursors,
    bool? loadingMore,
    String? errorKey,
  }) {
    return RecentReleasesState(
      status: status ?? this.status,
      items: items ?? this.items,
      cursors: cursors ?? this.cursors,
      loadingMore: loadingMore ?? this.loadingMore,
      errorKey: errorKey ?? this.errorKey,
    );
  }

  @override
  List<Object?> get props => [status, items, cursors, loadingMore, errorKey];
}
