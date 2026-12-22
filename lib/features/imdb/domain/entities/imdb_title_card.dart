import 'package:equatable/equatable.dart';

/// A movie / series as shown on a poster card in the "Similar titles" row.
class ImdbTitleCard extends Equatable {
  const ImdbTitleCard({
    required this.id,
    required this.name,
    required this.isSeries,
    this.year,
    this.rating,
    this.poster,
    this.genres = const [],
  });

  /// IMDb title id (`tt…`).
  final String id;
  final String name;

  /// True for series / mini-series, false for movies (incl. TV movies).
  final bool isSeries;
  final int? year;

  /// IMDb aggregate rating (e.g. 8.2), or null when not rated.
  final double? rating;

  /// Poster url, already resized for a card, or null.
  final String? poster;
  final List<String> genres;

  @override
  List<Object?> get props => [id, name, isSeries, year, rating, poster, genres];
}
