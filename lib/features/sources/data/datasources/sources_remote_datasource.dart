import '/core/errors/exceptions.dart';
import '/core/network/api_client.dart';
import '/core/network/api_response.dart';
import '../../domain/entities/link_source.dart';
import '../../domain/entities/source_result.dart';

/// `/api/sources*` — the link sources the admin manages (scripts on the
/// server). Errors come back as a [ServerException] whose message is the
/// server's key (`source_not_found`, `source_unavailable`, …).
abstract class SourcesRemoteDataSource {
  Future<List<LinkSource>> list({required bool series, required String lang});
  Future<List<SourceResult>> find(String key, Map<String, dynamic> query);
  Future<SourceEpisodes> episodes(String key, Map<String, dynamic> query);
  Future<List<SourceResult>> resolve(String key, Object? ref);
}

class SourcesRemoteDataSourceImpl implements SourcesRemoteDataSource {
  SourcesRemoteDataSourceImpl(this._api);

  final ApiClient _api;

  Future<dynamic> _call(Future<ApiResponse> Function() run) async {
    try {
      final res = await run();
      if (!res.success) throw ServerException(res.message ?? 'source_unavailable');
      return res.data;
    } on ServerException catch (e) {
      final key = e.serverMessage ?? e.message;
      const known = ['source_', 'cinema_', 'topcinema_'];
      throw ServerException(known.any(key.startsWith) ? key : 'source_unavailable');
    }
  }

  @override
  Future<List<LinkSource>> list({required bool series, required String lang}) async {
    final data = await _call(() => _api.get('/sources', queryParameters: {'type': series ? 'series' : 'movie', 'lang': lang}));
    final raw = data is Map ? data['sources'] : null;
    return raw is List
        ? raw.whereType<Map>().map((m) => LinkSource.fromJson(Map<String, dynamic>.from(m))).toList()
        : const [];
  }

  List<SourceResult> _results(dynamic raw, String key, String op, Object? input) => raw is List
      ? raw
          .whereType<Map>()
          .map((m) => SourceResult.fromJson(Map<String, dynamic>.from(m), (key: key, op: op, input: input)))
          .toList()
      : const [];

  @override
  Future<List<SourceResult>> find(String key, Map<String, dynamic> query) async {
    final data = await _call(() => _api.post('/sources/${Uri.encodeComponent(key)}/find', data: query));
    return _results(data is Map ? data['results'] : null, key, 'find', query);
  }

  @override
  Future<SourceEpisodes> episodes(String key, Map<String, dynamic> query) async {
    final data = await _call(() => _api.post('/sources/${Uri.encodeComponent(key)}/episodes', data: query));
    final d = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
    List<SourceEpisode> eps(dynamic raw) => raw is List
        ? raw.whereType<Map>().map((m) => SourceEpisode.fromJson(Map<String, dynamic>.from(m))).toList()
        : const [];
    final seasons = d['seasons'] is List
        ? (d['seasons'] as List).whereType<Map>().map((m) {
            final j = Map<String, dynamic>.from(m);
            return SourceSeason(
              number: (j['number'] as num?)?.toInt() ?? 0,
              title: (j['title'] ?? '').toString(),
              ref: j['ref'],
              episodes: j['episodes'] is List ? eps(j['episodes']) : null,
            );
          }).toList()
        : const <SourceSeason>[];
    return SourceEpisodes(
      seasons: seasons,
      episodes: eps(d['episodes']),
      season: (d['season'] as num?)?.toInt(),
      name: d['name']?.toString(),
      results: d['results'] is List ? _results(d['results'], key, 'episodes', query) : null,
      candidates: [
        if (d['candidates'] is List)
          for (final m in (d['candidates'] as List).whereType<Map>())
            if (m['ref'] != null && (m['title'] ?? '').toString().isNotEmpty)
              SourceCandidate(title: m['title'].toString(), ref: m['ref'] as Object),
      ],
    );
  }

  @override
  Future<List<SourceResult>> resolve(String key, Object? ref) async {
    final data = await _call(() => _api.post('/sources/${Uri.encodeComponent(key)}/resolve', data: {'ref': ref}));
    return _results(data is Map ? data['results'] : null, key, 'resolve', ref);
  }
}
