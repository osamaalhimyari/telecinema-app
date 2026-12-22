import 'package:equatable/equatable.dart';

import 'imdb_cast_member.dart';
import 'imdb_title_card.dart';

/// One of IMDb's "more like this" titles together with the ids of its top-billed
/// actors, which the ranking compares against the current title's cast.
class ImdbSimilarCandidate extends Equatable {
  const ImdbSimilarCandidate({required this.card, this.castIds = const {}});

  final ImdbTitleCard card;

  /// IMDb name ids (`nm…`) of the candidate's top-billed actors.
  final Set<String> castIds;

  @override
  List<Object?> get props => [card, castIds];
}

/// Everything the similar-titles section needs about one title, from a single
/// request: its own genres / rating / cast and IMDb's unranked similar list.
class ImdbSimilarResult extends Equatable {
  const ImdbSimilarResult({
    this.isSeries,
    this.genres = const [],
    this.rating,
    this.cast = const [],
    this.candidates = const [],
  });

  /// Whether IMDb classes the title as a series; null when it reports no type.
  final bool? isSeries;
  final List<String> genres;
  final double? rating;
  final List<ImdbCastMember> cast;

  /// IMDb's own similar list, in IMDb's order (not yet re-ranked).
  final List<ImdbSimilarCandidate> candidates;

  @override
  List<Object?> get props => [isSeries, genres, rating, cast, candidates];
}
