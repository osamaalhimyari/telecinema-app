import 'dart:convert';

import '/core/errors/exceptions.dart';
import '/logic/storage/key_value_storage.dart';
import '/logic/storage/shared_prefs_storage.dart';
import '../domain/entities/topcinema_candidate.dart';
import '../domain/entities/topcinema_series.dart';
import '../domain/entities/topcinema_source.dart';
import 'datasources/topcinema_remote_datasource.dart';

/// The next episode found on the site, with its qualities.
class NextEpisodeFound {
  const NextEpisodeFound({required this.season, required this.episode, required this.sources});

  /// Null for a show without seasons.
  final int? season;
  final int episode;
  final List<TopcinemaSource> sources;
}

/// "Add the next episode": finds the episode after the room's latest one on
/// "Direct download" without the usual steps (name, mirror, season, episode).
///
/// The name and mirror that found a show are remembered on this phone per
/// IMDB id (by the normal picker and by this class). Without them, the show's
/// name taken from the video's name is tried on every mirror.
///
/// There is no screen here to choose a show on, so a name is used only when
/// the site has one show that certainly is it; a name that could be several
/// shows counts as not found, rather than adding another show's episode.
class TopcinemaNextEpisode {
  TopcinemaNextEpisode(this._datasource, this._storage);

  final TopcinemaRemoteDataSource _datasource;
  final KeyValueStorage _storage;

  void remember(String imdbId, {required String name, required String host}) {
    if (imdbId.isEmpty || name.isEmpty || host.isEmpty) return;
    _storage.setString(StorageKeys.topcinemaShow(imdbId), jsonEncode({'name': name, 'host': host}));
  }

  /// Quality keys a source can have, best first, with their names.
  static const qualityNames = {'x': '1080p', 'h': '720p', 'n': '480p', 'l': '240p'};

  /// The quality remembered for this show (`x`, `h`, `n`, `l`), or null.
  String? savedQuality(String imdbId) {
    if (imdbId.isEmpty) return null;
    final q = _storage.getString(StorageKeys.topcinemaQuality(imdbId));
    return qualityNames.containsKey(q) ? q : null;
  }

  /// Remembers [quality] for this show; null forgets it (Moby then stops
  /// downloading next episodes by itself).
  void saveQuality(String imdbId, String? quality) {
    if (imdbId.isEmpty) return;
    if (quality == null) {
      _storage.remove(StorageKeys.topcinemaQuality(imdbId));
    } else if (qualityNames.containsKey(quality)) {
      _storage.setString(StorageKeys.topcinemaQuality(imdbId), quality);
    }
  }

  ({String name, String host})? _saved(String imdbId) {
    try {
      final raw = jsonDecode(_storage.getString(StorageKeys.topcinemaShow(imdbId)) ?? '');
      if (raw is Map && raw['name'] is String && raw['host'] is String) {
        return (name: raw['name'] as String, host: raw['host'] as String);
      }
    } catch (_) {}
    return null;
  }

  /// The episode after [season]/[episode]. Throws a [ServerException] whose
  /// message is a translation key: `topcinema_no_newer_episode`,
  /// `topcinema_show_not_found`, `topcinema_unavailable` or `topcinema_not_found`.
  Future<NextEpisodeFound> find({
    required String imdbId,
    required List<String> showNames,
    required int? season,
    required int episode,
  }) async {
    final saved = _saved(imdbId);
    final names = <String>{
      if (saved != null) saved.name,
      for (final n in showNames) slugify(n),
    }.where((n) => n.isNotEmpty).toList();

    List<String>? allHosts;
    var unreachable = false;
    for (final name in names) {
      // The saved mirror first; the others only when it fails.
      final hosts = <String>[if (saved != null) saved.host];
      final tried = <String>{};
      var expanded = false;
      while (true) {
        final host = hosts.where((h) => !tried.contains(h)).firstOrNull;
        if (host == null) {
          if (expanded) break;
          expanded = true;
          try {
            allHosts ??= [for (final h in await _datasource.hosts()) h.url];
          } catch (_) {
            allHosts = const [];
            unreachable = true;
          }
          hosts.addAll(allHosts);
          continue;
        }
        tried.add(host);
        final TopcinemaSeries series;
        try {
          series = await _datasource.series(name: name, host: host, choose: true);
        } on TopcinemaChoiceNeeded {
          // Several shows could be meant: not found under this name.
          continue;
        } catch (e) {
          // Not on this mirror, or the mirror failed: try the next one.
          if (e is! ServerException || e.message != 'topcinema_not_found') unreachable = true;
          continue;
        }
        remember(imdbId, name: name, host: host);
        return _next(series, season, episode);
      }
    }
    throw ServerException(unreachable ? 'topcinema_unavailable' : 'topcinema_show_not_found');
  }

  /// The next episode in the same season, else the first of the next season.
  Future<NextEpisodeFound> _next(TopcinemaSeries series, int? season, int episode) async {
    final seasons = [...series.seasons]..sort((a, b) => a.number.compareTo(b.number));
    final bySeason = season != null && seasons.length > 1;

    Future<List<TopcinemaEpisode>> episodesOf(TopcinemaSeason s) async =>
        (await _datasource.series(url: s.url)).episodes;

    final current = bySeason ? seasons.where((s) => s.number == season).firstOrNull : null;
    if (bySeason && current == null) throw const ServerException('topcinema_no_newer_episode');
    final list = current == null ? series.episodes : await episodesOf(current);
    final after = _lowest(list.where((e) => e.number > episode));
    if (after != null) return _resolve(season, after);

    if (bySeason) {
      final nextSeason = seasons.where((s) => s.number > season).firstOrNull;
      if (nextSeason != null) {
        final first = _lowest(await episodesOf(nextSeason));
        if (first != null) return _resolve(nextSeason.number, first);
      }
    }
    throw const ServerException('topcinema_no_newer_episode');
  }

  Future<NextEpisodeFound> _resolve(int? season, TopcinemaEpisode ep) async {
    final sources = await _datasource.resolveEpisode(ep.url);
    return NextEpisodeFound(season: season, episode: ep.number, sources: sources);
  }

  static TopcinemaEpisode? _lowest(Iterable<TopcinemaEpisode> eps) {
    TopcinemaEpisode? low;
    for (final e in eps) {
      if (low == null || e.number < low.number) low = e;
    }
    return low;
  }

  /// Title → the site's url name, e.g. `Widow's Bay` → `widows-bay`.
  static String slugify(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r"['’`]"), '')
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
}
