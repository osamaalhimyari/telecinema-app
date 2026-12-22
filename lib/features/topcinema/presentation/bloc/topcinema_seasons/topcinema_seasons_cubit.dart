import '../../../domain/entities/topcinema_candidate.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/errors/exceptions.dart';
import '/core/utils/episode_naming.dart';
import '../../../data/datasources/topcinema_remote_datasource.dart';
import '../../../domain/entities/topcinema_series.dart';
import 'topcinema_seasons_state.dart';

/// Holds the series picker sheet's drill-down state (seasons → episodes →
/// qualities) and runs the on-device parses/resolves. Sheet-scoped: a fresh
/// instance per picker.
class TopcinemaSeasonsCubit extends Cubit<TopcinemaSeasonsState> {
  TopcinemaSeasonsCubit({
    required this.title,
    required this.name,
    required this.datasource,
    this.host,
    this.startUrl,
    this.year,
    int? wantSeason,
    int? wantEpisode,
    this.episodeNameOf,
  }) : _wantSeason = wantSeason,
       _wantEpisode = wantEpisode,
       super(const TopcinemaSeasonsState()) {
    _loadByName();
  }

  /// The title's release year: tells apart shows with the same name.
  final String? year;

  /// The show the user picked when the site had several: its page.
  String? pickedUrl;

  /// The episode to open straight away (asked for from an episode's page).
  /// Used once: when the site does not list it, the choices are shown.
  int? _wantSeason;
  int? _wantEpisode;

  /// IMDb's name of an episode; asked for as soon as one is opened so the
  /// video's title is ready when a quality is picked.
  final EpisodeNameLookup? episodeNameOf;

  final String title;
  final String name;
  final TopcinemaRemoteDataSource datasource;

  /// The mirror the viewer picked, pinned for this whole drill-down (later
  /// season/episode loads follow their own urls, which already carry the host).
  final String? host;

  /// A pasted series/season page url; when set it is opened directly instead
  /// of searching by [name].
  final String? startUrl;

  void _setError(Object error) {
    if (isClosed) return;
    emit(
      state.copyWith(
        loading: false,
        errorKey: error is ServerException ? error.message : 'topcinema_unavailable',
      ),
    );
  }

  /// Step 1: load the title → its seasons (and the entry season's episodes). A
  /// single-season title skips straight to the episodes step.
  Future<void> _loadByName() => _load(
    () => datasource.series(name: name, url: startUrl, host: host, year: year, choose: true),
  );

  /// One of the offered shows was picked: go on with it.
  Future<void> pickCandidate(TopcinemaCandidate c) {
    pickedUrl = c.url;
    emit(state.copyWith(loading: true, clearErrorKey: true, candidates: const []));
    return _load(() => datasource.seriesOf(c));
  }

  Future<void> _load(Future<TopcinemaSeries> Function() fetch) async {
    try {
      final s = await fetch();
      if (isClosed) return;
      // Straight to the wanted season, when the site lists it.
      final want = _wantSeason;
      if (want != null && s.seasons.length > 1) {
        final season = s.seasons.where((x) => x.number == want).firstOrNull;
        if (season != null) {
          emit(state.copyWith(seasons: s.seasons, clearErrorKey: true));
          await openSeason(season);
          return;
        }
        _wantSeason = null;
        _wantEpisode = null;
      }
      if (s.seasons.length <= 1) {
        emit(
          state.copyWith(
            seasons: s.seasons,
            clearErrorKey: true,
            episodes: s.episodes,
            selectedSeason: s.seasons.isNotEmpty ? s.seasons.first : null,
            clearSelectedSeason: s.seasons.isEmpty,
            step: TopcinemaStep.episodes,
            loading: false,
          ),
        );
        // One season listed: it must be the wanted one (or have no number).
        final listed = s.seasons.isNotEmpty ? s.seasons.first.number : 0;
        if (want == null || listed == want || (listed == 0 && want == 1)) {
          await _openWantedEpisode(s.episodes);
        } else {
          _wantEpisode = null;
        }
      } else {
        emit(
          state.copyWith(
            seasons: s.seasons,
            clearErrorKey: true,
            step: TopcinemaStep.seasons,
            loading: false,
          ),
        );
      }
    } on TopcinemaChoiceNeeded catch (e) {
      // Not sure which show was meant: never guess, ask.
      if (isClosed) return;
      emit(state.copyWith(loading: false, clearErrorKey: true, candidates: e.candidates));
    } catch (e) {
      _setError(e);
    }
  }

  /// Step 2: a season was tapped → load and show its episodes.
  Future<void> openSeason(TopcinemaSeason season) async {
    emit(
      state.copyWith(
        loading: true,
        clearErrorKey: true,
        selectedSeason: season,
        step: TopcinemaStep.episodes,
      ),
    );
    try {
      final s = await datasource.series(url: season.url);
      if (isClosed) return;
      emit(
        state.copyWith(
          episodes: s.episodes,
          seasons: s.seasons.isNotEmpty ? s.seasons : null,
          loading: false,
        ),
      );
      if (season.number == _wantSeason) await _openWantedEpisode(s.episodes);
      _wantSeason = null;
      _wantEpisode = null;
    } catch (e) {
      _setError(e);
    }
  }

  /// Opens the wanted episode when [episodes] lists it; asked only once.
  Future<void> _openWantedEpisode(List<TopcinemaEpisode> episodes) async {
    final want = _wantEpisode;
    _wantSeason = null;
    _wantEpisode = null;
    if (want == null) return;
    final ep = episodes.where((e) => e.number == want).firstOrNull;
    if (ep != null) await openEpisode(ep);
  }

  /// Step 3: an episode was tapped → resolve and show its qualities.
  Future<void> openEpisode(TopcinemaEpisode ep) async {
    emit(
      state.copyWith(
        loading: true,
        clearErrorKey: true,
        selectedEpisode: ep,
        step: TopcinemaStep.qualities,
      ),
    );
    final seasonNumber = state.selectedSeason?.number ?? 0;
    episodeNameOf?.call(seasonNumber > 0 ? seasonNumber : null, ep.number).ignore();
    try {
      final sources = await datasource.resolveEpisode(ep.url);
      if (isClosed) return;
      emit(
        state.copyWith(
          sources: sources,
          loading: false,
          errorKey: sources.isEmpty ? 'topcinema_not_found' : null,
        ),
      );
    } catch (e) {
      _setError(e);
    }
  }

  void back() {
    switch (state.step) {
      case TopcinemaStep.qualities:
        emit(state.copyWith(clearErrorKey: true, step: TopcinemaStep.episodes));
      case TopcinemaStep.episodes:
        emit(
          state.copyWith(
            clearErrorKey: true,
            step: state.seasons.length > 1 ? TopcinemaStep.seasons : TopcinemaStep.episodes,
          ),
        );
      case TopcinemaStep.seasons:
        emit(state.copyWith(clearErrorKey: true));
    }
  }

  bool get canGoBack =>
      state.step == TopcinemaStep.qualities ||
      (state.step == TopcinemaStep.episodes && state.seasons.length > 1);
}
