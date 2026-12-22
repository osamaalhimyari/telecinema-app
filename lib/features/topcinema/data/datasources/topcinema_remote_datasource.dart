import '/core/errors/exceptions.dart';
import '/core/network/api_client.dart';
import '../../domain/entities/topcinema_candidate.dart';
import '../../domain/entities/topcinema_host.dart';
import '../../domain/entities/topcinema_series.dart';
import '../../domain/entities/topcinema_source.dart';
import '../topcinema_match.dart';
import '../topcinema_scraper.dart';

/// The ISOLATED "second way" data source, split across the phone and the server
/// because each half can only be done from one of them:
///
///   * **Discovery** (seasons, episodes, movie pages) runs on the server
///     (the `topcinema` source script), or ON-DEVICE through
///     [TopcinemaScraper] when the user turned that off in Settings. Whichever goes first, the other is
///     its backup, because a network may block the site for one of them.
///   * **Resolution** (page → direct MP4) runs ON THE SERVER — the file host
///     binds the CDN link to the IP that asked for it, and it is the server
///     that downloads the file for a `download` room. A link resolved on the
///     phone would only ever work on that phone.
///   * **The mirror list** comes from the server's admin-managed sources table,
///     so a rotated domain doesn't need an app update.
///
/// The resolved link is handed to the existing Create Room screen, so this
/// feature never touches the rooms feature's code, only its UI route.
///
/// **Not sure which title.** A name can match several titles (dune → Dune 2021,
/// Dune Part Two 2024). A search by name uses a page without asking only when
/// it is the certain one (the same title and year, or the only page with that
/// exact title — see `rankTopcinemaPages`). When it is not sure:
///   * `choose: true` → it throws [TopcinemaChoiceNeeded] with the candidates,
///     best first. Show them, then go on with the picked one:
///     [TopcinemaChoice.resolveCandidate] for a movie,
///     [TopcinemaChoice.seriesOf] for a series.
///   * `choose: false` (the default, for callers without a choice screen) →
///     the best candidate is used.
abstract class TopcinemaRemoteDataSource {
  /// The mirrors the viewer may pick between.
  Future<List<TopcinemaHost>> hosts();

  /// Opens a series by editable [name] (its url slug), or loads a specific
  /// season page by [url] (when switching seasons). [host] pins the mirror the
  /// viewer picked (only used with [name]; a [url] already carries its host).
  /// [year] (four digits, when known) tells two shows with one name apart.
  /// With [choose], throws [TopcinemaChoiceNeeded] when it is not sure which
  /// show [name] means.
  Future<TopcinemaSeries> series({String? name, String? url, String? host, String? year, bool choose = false});

  /// Resolves a page (an episode's, or a movie's) to its downloadable qualities.
  Future<List<TopcinemaSource>> resolveEpisode(String episodeUrl);

  /// Resolves a movie (by editable name slug) to its downloadable qualities.
  /// [host] pins the mirror the viewer picked. [year] (four digits, when
  /// known) tells a film from its remake or sequel. With [choose], throws
  /// [TopcinemaChoiceNeeded] when it is not sure which film [title] means.
  Future<List<TopcinemaSource>> resolveMovie(String title, {String? host, String? year, bool choose = false});
}

/// Going on after the user picked one of [TopcinemaChoiceNeeded.candidates].
extension TopcinemaChoice on TopcinemaRemoteDataSource {
  /// The picked movie's downloadable qualities.
  Future<List<TopcinemaSource>> resolveCandidate(TopcinemaCandidate candidate) => resolveEpisode(candidate.url);

  /// The picked show's seasons + episodes.
  Future<TopcinemaSeries> seriesOf(TopcinemaCandidate candidate) => series(url: candidate.url);
}

class TopcinemaRemoteDataSourceImpl implements TopcinemaRemoteDataSource {
  TopcinemaRemoteDataSourceImpl(this._scraper, this._api, {required bool Function() serverFirst})
    : _serverFirst = serverFirst;

  final TopcinemaScraper _scraper;
  final ApiClient _api;

  /// The Settings choice, read on every search.
  final bool Function() _serverFirst;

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
  Future<TopcinemaSeries> series({String? name, String? url, String? host, String? year, bool choose = false}) async {
    if (url != null && url.isNotEmpty) {
      return _search(
        phone: () => _scraper.seasonPage(url),
        server: () => _serverSeries({'name': name ?? '', 'type': 'series', 'seasonRef': url}),
      );
    }
    if (name != null && name.isNotEmpty && host != null && host.isNotEmpty) {
      return _search(
        phone: () => _phoneSeries(name, host, year, choose),
        server: () => _serverSeries({'name': name, 'type': 'series', 'site': host, 'year': ?year, if (choose) 'choose': true}),
      );
    }
    throw const ServerException('topcinema_not_found');
  }

  Future<TopcinemaSeries> _phoneSeries(String name, String host, String? year, bool choose) async {
    try {
      return await _scraper.seriesByName(name, host: host, year: year);
    } on TopcinemaChoiceNeeded catch (choice) {
      if (choose) rethrow;
      // No choice screen: the best candidate that opens.
      for (final c in choice.candidates.take(topcinemaBlindTries)) {
        try {
          return await _scraper.seasonPage(c.url);
        } on ServerException catch (e) {
          if (e.message != 'topcinema_not_found') rethrow;
        }
      }
      throw const ServerException('topcinema_not_found');
    }
  }

  @override
  Future<List<TopcinemaSource>> resolveEpisode(String episodeUrl) => _resolve(episodeUrl);

  @override
  Future<List<TopcinemaSource>> resolveMovie(String title, {String? host, String? year, bool choose = false}) async {
    if (host == null || host.isEmpty) throw const ServerException('topcinema_not_found');
    return _search(
      phone: () => _phoneMovie(title, host, year, choose),
      server: () => _serverMovie({'name': title, 'type': 'movie', 'site': host, 'year': ?year, if (choose) 'choose': true}),
    );
  }

  Future<List<TopcinemaSource>> _phoneMovie(String title, String host, String? year, bool choose) async {
    // The phone finds the candidate pages; only the server can tell which one
    // actually resolves, so they are tried in order. A mirror that is reachable
    // but has nothing (`not_found`) moves on to the next candidate; one that is
    // unreachable is a different problem and stops the walk.
    List<String> pages;
    try {
      pages = await _scraper.moviePages(title, host: host, year: year);
    } on TopcinemaChoiceNeeded catch (e) {
      if (choose) rethrow;
      // No choice screen: the best candidates, in order.
      pages = [for (final c in e.candidates.take(topcinemaBlindTries)) c.url];
    }
    for (final page in pages) {
      try {
        return await _resolve(page);
      } on ServerException catch (e) {
        if (e.message != 'topcinema_not_found') rethrow;
      }
    }
    throw const ServerException('topcinema_not_found');
  }

  /// Runs the search where Settings says (the server by default); when it fails,
  /// the other one. If both fail the first one's error is shown.
  ///
  /// [TopcinemaChoiceNeeded] is an answer, not a failure: it goes to the caller
  /// from whichever side gave it, and never starts the backup search.
  Future<T> _search<T>({required Future<T> Function() phone, required Future<T> Function() server}) async {
    final (first, backup) = _serverFirst() ? (server, phone) : (phone, server);
    try {
      return await first();
    } on TopcinemaChoiceNeeded {
      rethrow;
    } on ServerException catch (firstError) {
      try {
        return await backup();
      } on TopcinemaChoiceNeeded {
        rethrow;
      } on ServerException {
        throw firstError;
      }
    }
  }

  Future<dynamic> _serverSearch(String op, Map<String, dynamic> query) async {
    try {
      final res = await _api.post('/sources/topcinema/$op', data: query);
      if (res.success) return res.data;
    } on ServerException catch (e) {
      if (e.statusCode != 404) throw const ServerException('topcinema_unavailable');
    }
    throw const ServerException('topcinema_not_found');
  }

  /// `[{title|label, ref: page url}]` from the server → candidates.
  static List<TopcinemaCandidate> _candidates(dynamic raw, {required bool isSeries}) => [
    if (raw is List)
      for (final m in raw.whereType<Map>())
        if (m['ref'] is String && (m['ref'] as String).isNotEmpty)
          TopcinemaCandidate(
            title: (m['title'] ?? m['label'] ?? '').toString(),
            url: m['ref'] as String,
            isSeries: isSeries,
          ),
  ];

  Future<TopcinemaSeries> _serverSeries(Map<String, dynamic> query) async {
    final data = await _serverSearch('episodes', query);
    // Not sure which show: the server sent the shows to choose from.
    final choice = _candidates(data is Map ? data['candidates'] : null, isSeries: true);
    if (choice.isNotEmpty) throw TopcinemaChoiceNeeded(choice);
    // The script names a page url `ref`; the entities call it `url`.
    List<Map<String, dynamic>> pages(dynamic raw) => raw is List
        ? raw.whereType<Map>().map((m) => {...Map<String, dynamic>.from(m), 'url': m['ref']}).toList()
        : const [];
    final series = TopcinemaSeries.fromJson({
      'seasons': pages(data is Map ? data['seasons'] : null),
      'episodes': pages(data is Map ? data['episodes'] : null),
    });
    if (series.seasons.isEmpty && series.episodes.isEmpty) {
      throw const ServerException('topcinema_not_found');
    }
    return series;
  }

  Future<List<TopcinemaSource>> _serverMovie(Map<String, dynamic> query) async {
    final data = await _serverSearch('find', query);
    final raw = data is Map ? data['results'] : null;
    // Not sure which film: the results are the films to choose from — a page
    // url as `ref` and no link.
    if (raw is List && raw.isNotEmpty && raw.every((m) => m is Map && (m['url'] ?? '').toString().isEmpty)) {
      final choice = _candidates(raw, isSeries: false);
      if (choice.isNotEmpty) throw TopcinemaChoiceNeeded(choice);
    }
    final sources = <TopcinemaSource>[
      if (raw is List)
        for (final m in raw.whereType<Map>())
          TopcinemaSource.fromJson({
            if (m['extra'] is Map) ...Map<String, dynamic>.from(m['extra'] as Map),
            'label': m['label'],
            'url': m['url'],
          }),
    ].where((s) => s.url.isNotEmpty).toList(growable: false);
    if (sources.isEmpty) throw const ServerException('topcinema_not_found');
    return sources;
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
