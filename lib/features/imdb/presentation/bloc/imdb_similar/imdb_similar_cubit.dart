import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/imdb_similar_datasource.dart';
import '../../../domain/entities/imdb_title_card.dart';
import '../../../domain/imdb_similar_ranker.dart';
import 'imdb_similar_state.dart';

/// Drives the cast + similar-titles section: one request on open for the cast
/// and the re-ranked similar list, then one request per distinct set of
/// selected actors, cached so toggling back is instant. Section-scoped — a
/// fresh instance per detail page.
class ImdbSimilarCubit extends Cubit<ImdbSimilarState> {
  ImdbSimilarCubit({required this.imdbId, required this.isSeries, required this.datasource})
    : super(const ImdbSimilarState()) {
    _init();
  }

  final String imdbId;

  /// What the page already knows the title to be; used when IMDb reports no type.
  final bool isSeries;
  final ImdbSimilarDataSource datasource;

  /// Bumped on every selection change; a response only touches what is on
  /// screen if its number is still the latest.
  int _request = 0;

  Future<void> _init() async {
    try {
      final result = await datasource.fetchOverview(imdbId);
      if (isClosed) return;
      emit(
        state.copyWith(
          status: ImdbSimilarStatus.ready,
          cast: result.cast,
          similar: rankSimilarTitles(
            genres: result.genres,
            castIds: {for (final c in result.cast) c.id},
            rating: result.rating,
            isSeries: result.isSeries ?? isSeries,
            candidates: result.candidates,
          ),
        ),
      );
    } catch (_) {
      if (!isClosed) emit(state.copyWith(status: ImdbSimilarStatus.failure));
    }
  }

  /// Adds [actorId] to the filter, or removes it when already selected.
  Future<void> toggleActor(String actorId) async {
    final selected = List<String>.from(state.selectedActorIds);
    if (!selected.remove(actorId)) selected.add(actorId);
    await _select(selected);
  }

  /// Drops the filter; the similar list is shown again without a refetch.
  void clearFilter() {
    if (!state.hasFilter) return;
    _request++;
    emit(state.copyWith(selectedActorIds: const [], filterLoading: false));
  }

  Future<void> _select(List<String> selected) async {
    final request = ++_request;
    final key = ImdbSimilarState.actorsKey(selected);
    // No filter, or a set already fetched → switch instantly.
    if (selected.isEmpty || state.titlesByActors.containsKey(key)) {
      emit(state.copyWith(selectedActorIds: selected, filterLoading: false));
      return;
    }
    emit(state.copyWith(selectedActorIds: selected, filterLoading: true));
    try {
      final found = await datasource.fetchByActors(selected.toList()..sort());
      if (isClosed) return;
      final cache = Map<String, List<ImdbTitleCard>>.from(state.titlesByActors)
        ..[key] = [
          for (final t in found)
            if (t.id != imdbId) t,
        ];
      // A late answer for an older selection is still worth keeping, but must
      // not clear the spinner of the request that replaced it. Compared by
      // selection rather than request number, so going A → A+B → A is served by
      // whichever of the two A requests lands first.
      final onScreen = ImdbSimilarState.actorsKey(state.selectedActorIds) == key;
      emit(
        state.copyWith(
          titlesByActors: cache,
          filterLoading: onScreen ? false : state.filterLoading,
        ),
      );
    } catch (_) {
      // Failures are not cached, so picking the same actors again retries.
      if (!isClosed && request == _request) emit(state.copyWith(filterLoading: false));
    }
  }
}
