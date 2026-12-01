import '/core/errors/exceptions.dart';
import '/core/network/api_client.dart';
import '../../domain/entities/topcinema_host.dart';
import '../../domain/entities/topcinema_series.dart';
import '../../domain/entities/topcinema_source.dart';
import '../topcinema_scraper.dart';

/// The ISOLATED "second way" data source, split across the phone and the server
/// because each half can only be done from one of them:
///
///   * **Discovery** (seasons, episodes, movie pages) runs ON-DEVICE through
///     [TopcinemaScraper] — the deployed server's IP is blocked by topcinema,
///     the phone's network reaches it fine.
///   * **Resolution** (page → direct MP4) runs ON THE SERVER — the file host
///     binds the CDN link to the IP that asked for it, and it is the server
///     that downloads the file for a `download` room. A link resolved on the
///     phone would only ever work on that phone.
///   * **The mirror list** comes from the server's admin-managed sources table,
///     so a rotated domain doesn't need an app update.
///
/// The resolved link is handed to the existing Create Room screen, so this
/// feature never touches the rooms feature's code, only its UI route.
abstract class TopcinemaRemoteDataSource {
  /// The mirrors the viewer may pick between.
  Future<List<TopcinemaHost>> hosts();

  /// Opens a series by editable [name] (its url slug), or loads a specific
  /// season page by [url] (when switching seasons). [host] pins the mirror the
  /// viewer picked (only used with [name]; a [url] already carries its host).
  Future<TopcinemaSeries> series({String? name, String? url, String? host});

  /// Resolves a parsed episode page to its downloadable qualities.
  Future<List<TopcinemaSource>> resolveEpisode(String episodeUrl);

  /// Resolves a movie (by editable name slug) to its downloadable qualities.
  /// [host] pins the mirror the viewer picked.
  Future<List<TopcinemaSource>> resolveMovie(String title, {String? host});
}

class TopcinemaRemoteDataSourceImpl implements TopcinemaRemoteDataSource {
  TopcinemaRemoteDataSourceImpl(this._scraper, this._api);

  final TopcinemaScraper _scraper;
  final ApiClient _api;

  @override
  Future<List<TopcinemaHost>> hosts() async {
    final data = await _get('/topcinema/hosts');
    final raw = (data is Map<String, dynamic>) ? data['hosts'] : null;
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((m) => TopcinemaHost.fromJson(Map<String, dynamic>.from(m)))
        .where((h) => h.url.isNotEmpty)
        .toList(growable: false);
  }

  @override
  Future<TopcinemaSeries> series({String? name, String? url, String? host}) {
    if (url != null && url.isNotEmpty) return _scraper.seasonPage(url);
    if (name != null && name.isNotEmpty && host != null && host.isNotEmpty) {
      return _scraper.seriesByName(name, host: host);
    }
    throw const ServerException('topcinema_not_found');
  }

  @override
  Future<List<TopcinemaSource>> resolveEpisode(String episodeUrl) => _resolve(episodeUrl);

  @override
  Future<List<TopcinemaSource>> resolveMovie(String title, {String? host}) async {
    if (host == null || host.isEmpty) throw const ServerException('topcinema_not_found');

    // The phone finds the candidate pages; only the server can tell which one
    // actually resolves, so they are tried in order. A mirror that is reachable
    // but has nothing (`not_found`) moves on to the next candidate; one that is
    // unreachable is a different problem and stops the walk.
    final pages = await _scraper.moviePages(title, host: host);
    for (final page in pages) {
      try {
        return await _resolve(page);
      } on ServerException catch (e) {
        if (e.message != 'topcinema_not_found') rethrow;
      }
    }
    throw const ServerException('topcinema_not_found');
  }

  /// Hands a discovered page url to the server, which walks it to the file host
  /// and returns the direct links — bound to the server's own IP, so the
  /// `download` room can actually fetch them.
  Future<List<TopcinemaSource>> _resolve(String pageUrl) async {
    final data = await _get('/topcinema/resolve', query: {'pageUrl': pageUrl});
    final raw = (data is Map<String, dynamic>) ? data['sources'] : null;
    final sources = (raw is List)
        ? raw
              .whereType<Map>()
              .map((m) => TopcinemaSource.fromJson(Map<String, dynamic>.from(m)))
              .toList(growable: false)
        : const <TopcinemaSource>[];
    if (sources.isEmpty) throw const ServerException('topcinema_not_found');
    return sources;
  }

  /// Calls the API and normalizes failures to the two keys the picker
  /// translates. The controller answers 404 with `topcinema_not_found` (the
  /// site had nothing) and 502 when the site itself couldn't be reached.
  Future<dynamic> _get(String path, {Map<String, dynamic>? query}) async {
    try {
      final res = await _api.get(path, queryParameters: query);
      return res.data;
    } on ServerException catch (e) {
      if (e.statusCode == 404 || e.serverMessage == 'topcinema_not_found') {
        throw const ServerException('topcinema_not_found');
      }
      throw const ServerException('topcinema_unavailable');
    }
  }
}
