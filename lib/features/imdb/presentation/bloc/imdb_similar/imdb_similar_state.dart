import 'package:equatable/equatable.dart';

import '../../../domain/entities/imdb_cast_member.dart';
import '../../../domain/entities/imdb_title_card.dart';

enum ImdbSimilarStatus { loading, ready, failure }

/// State for the cast + similar-titles section.
class ImdbSimilarState extends Equatable {
  const ImdbSimilarState({
    this.status = ImdbSimilarStatus.loading,
    this.cast = const [],
    this.similar = const [],
    this.selectedActorIds = const [],
    this.titlesByActors = const {},
    this.filterLoading = false,
  });

  final ImdbSimilarStatus status;
  final List<ImdbCastMember> cast;

  /// IMDb's similar list, already re-ranked for this title.
  final List<ImdbTitleCard> similar;

  /// Actors picked as a filter, in the order they were tapped.
  final List<String> selectedActorIds;

  /// Actor-filter results already fetched, keyed by [actorsKey].
  final Map<String, List<ImdbTitleCard>> titlesByActors;

  /// True while the current selection's titles are being fetched.
  final bool filterLoading;

  /// Order-independent cache key for a set of actor ids.
  static String actorsKey(Iterable<String> ids) => (ids.toList()..sort()).join(',');

  bool get hasFilter => selectedActorIds.isNotEmpty;

  /// The selected actors, in the order they were tapped.
  List<ImdbCastMember> get selectedCast => [
    for (final id in selectedActorIds)
      for (final c in cast)
        if (c.id == id) c,
  ];

  /// The poster row's content: the similar list, or the current filter's titles.
  List<ImdbTitleCard> get titles =>
      hasFilter ? (titlesByActors[actorsKey(selectedActorIds)] ?? const []) : similar;

  /// Nothing worth showing (unknown id, load failure, or neither cast nor
  /// similar titles) — the section collapses.
  bool get isEmpty =>
      status == ImdbSimilarStatus.failure ||
      (status == ImdbSimilarStatus.ready && cast.isEmpty && similar.isEmpty);

  ImdbSimilarState copyWith({
    ImdbSimilarStatus? status,
    List<ImdbCastMember>? cast,
    List<ImdbTitleCard>? similar,
    List<String>? selectedActorIds,
    Map<String, List<ImdbTitleCard>>? titlesByActors,
    bool? filterLoading,
  }) {
    return ImdbSimilarState(
      status: status ?? this.status,
      cast: cast ?? this.cast,
      similar: similar ?? this.similar,
      selectedActorIds: selectedActorIds ?? this.selectedActorIds,
      titlesByActors: titlesByActors ?? this.titlesByActors,
      filterLoading: filterLoading ?? this.filterLoading,
    );
  }

  @override
  List<Object?> get props => [
    status,
    cast,
    similar,
    selectedActorIds,
    titlesByActors,
    filterLoading,
  ];
}
