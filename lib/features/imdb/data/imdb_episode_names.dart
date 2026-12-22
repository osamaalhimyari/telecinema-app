import '../domain/entities/imdb_episode.dart';
import 'imdb_ratings_datasource.dart';

/// IMDb's name for an episode (`Pilot`), used to title a room's videos
/// (`S1E1 (Pilot)`) whatever source the video itself comes from. One request
/// per season, remembered while the app runs.
class ImdbEpisodeNames {
  ImdbEpisodeNames(this._datasource);

  final ImdbRatingsDataSource _datasource;
  final _seasons = <String, Future<List<ImdbEpisode>>>{};

  /// The episode's name, or null when IMDb has none or cannot be reached (the
  /// title is then just the number).
  Future<String?> nameOf(String? imdbId, int? season, int episode) async {
    if (imdbId == null || !RegExp(r'^tt\d+$').hasMatch(imdbId)) return null;
    final s = season == null || season < 1 ? 1 : season;
    final key = '$imdbId/$s';
    final future = _seasons[key] ??= _datasource
        .fetchSeason(imdbId: imdbId, season: s)
        .then((r) => r.episodes)
        .timeout(const Duration(seconds: 8));
    try {
      final list = await future;
      for (final e in list) {
        if (e.episode == episode) return e.title;
      }
      return null;
    } catch (_) {
      _seasons.remove(key); // try again next time
      return null;
    }
  }
}
