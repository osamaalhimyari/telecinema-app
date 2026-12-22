import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import '/core/config/endpoints.dart';
import '/core/errors/exceptions.dart';
import '../domain/entities/imdb_cast_member.dart';
import '../domain/entities/imdb_similar_result.dart';
import '../domain/entities/imdb_title_card.dart';

/// ISOLATED on-device source for a title's cast and similar titles.
///
/// Same public IMDb GraphQL endpoint as the ratings source, no backend and no
/// key. Throws [ServerException] with the stable key `imdb_unavailable` on any
/// transport failure; an unknown id resolves to an empty result.
abstract class ImdbSimilarDataSource {
  /// The title's own genres / rating / top cast plus IMDb's similar list (with
  /// each candidate's top-billed actor ids), in one request.
  Future<ImdbSimilarResult> fetchOverview(String imdbId);

  /// Movies and series credited to ALL of [nameIds] (`nm…`), most-voted first.
  Future<List<ImdbTitleCard>> fetchByActors(List<String> nameIds);
}

class ImdbSimilarDataSourceImpl implements ImdbSimilarDataSource {
  ImdbSimilarDataSourceImpl([http.Client? client]) : _client = client ?? http.Client();

  final http.Client _client;

  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36';
  static const _timeout = Duration(seconds: 20);

  /// Same headers as the ratings source — `x-imdb-client-name` is the one the
  /// edge requires (403 without it).
  static const _headers = <String, String>{
    'Content-Type': 'application/json',
    'User-Agent': _ua,
    'x-imdb-client-name': 'telecinema-app',
    'x-imdb-user-country': 'US',
    'x-imdb-user-language': 'en-US',
  };

  static const _overviewQuery = r'''
query Similar($id: ID!) {
  title(id: $id) {
    titleType { id }
    genres { genres { text } }
    ratingsSummary { aggregateRating }
    credits(first: 12, filter: {categories: ["actor", "actress"]}) {
      edges { node {
        name { id nameText { text } primaryImage { url width height } }
        ... on Cast { characters { name } }
      } }
    }
    moreLikeThisTitles(first: 25) {
      edges { node {
        id
        titleText { text }
        titleType { id }
        releaseYear { year }
        ratingsSummary { aggregateRating voteCount }
        primaryImage { url }
        genres { genres { text } }
        credits(first: 6, filter: {categories: ["actor", "actress"]}) {
          edges { node { name { id } } }
        }
      } }
    }
  }
}''';

  static const _byActorsQuery = r'''
query ByActors($c: AdvancedTitleSearchConstraints!) {
  advancedTitleSearch(first: 30, constraints: $c, sort: {sortBy: USER_RATING_COUNT, sortOrder: DESC}) {
    edges { node { title {
      id
      titleText { text }
      titleType { id }
      releaseYear { year }
      ratingsSummary { aggregateRating voteCount }
      primaryImage { url }
      genres { genres { text } }
    } } }
  }
}''';

  /// Kinds asked of the search (it has no use for episodes, games, shorts…).
  static const _searchTypes = ['movie', 'tvSeries', 'tvMiniSeries', 'tvMovie'];

  /// An actor's talk-show / news / game-show guest spots are credits too and
  /// would otherwise crowd out their real work.
  static const _excludedGenres = ['Talk-Show', 'News', 'Game-Show', 'Reality-TV'];

  static const _seriesTypes = {'tvSeries', 'tvMiniSeries'};
  static const _movieTypes = {'movie', 'tvMovie', 'video', 'tvSpecial'};

  @override
  Future<ImdbSimilarResult> fetchOverview(String imdbId) async {
    final json = await _post(_overviewQuery, {'id': imdbId});
    final title = _map(_map(json['data'])?['title']);
    if (title == null) return const ImdbSimilarResult();

    final cast = <ImdbCastMember>[];
    final seenCast = <String>{};
    for (final e in _edges(title['credits'])) {
      final member = _parseCast(_map(e['node']));
      if (member != null && seenCast.add(member.id)) cast.add(member);
    }

    final candidates = <ImdbSimilarCandidate>[];
    final seen = <String>{imdbId};
    for (final e in _edges(title['moreLikeThisTitles'])) {
      final node = _map(e['node']);
      final card = _parseCard(node);
      if (card == null || !seen.add(card.id)) continue;
      final castIds = <String>{};
      for (final c in _edges(node?['credits'])) {
        final id = _map(_map(c['node'])?['name'])?['id'];
        if (id is String && id.isNotEmpty) castIds.add(id);
      }
      candidates.add(ImdbSimilarCandidate(card: card, castIds: castIds));
    }

    final type = _map(title['titleType'])?['id'];
    return ImdbSimilarResult(
      isSeries: _seriesTypes.contains(type)
          ? true
          : (_movieTypes.contains(type) ? false : null),
      genres: _genres(title),
      rating: _asDouble(_map(title['ratingsSummary'])?['aggregateRating']),
      cast: cast,
      candidates: candidates,
    );
  }

  @override
  Future<List<ImdbTitleCard>> fetchByActors(List<String> nameIds) async {
    if (nameIds.isEmpty) return const [];
    final json = await _post(_byActorsQuery, {
      'c': {
        'creditedNameConstraint': {'allNameIds': nameIds},
        'titleTypeConstraint': {'anyTitleTypeIds': _searchTypes},
        'genreConstraint': {'excludeGenreIds': _excludedGenres},
      },
    });
    final out = <ImdbTitleCard>[];
    final seen = <String>{};
    for (final e in _edges(_map(json['data'])?['advancedTitleSearch'])) {
      final card = _parseCard(_map(_map(e['node'])?['title']));
      if (card != null && seen.add(card.id)) out.add(card);
    }
    return out;
  }

  Future<Map<String, dynamic>> _post(String query, Map<String, dynamic> variables) async {
    try {
      final res = await _client
          .post(
            Uri.parse(Endpoints.imdbGraphql),
            headers: _headers,
            body: jsonEncode({'query': query, 'variables': variables}),
          )
          .timeout(_timeout);
      if (res.statusCode != 200) {
        debugPrint('IMDb similar: HTTP ${res.statusCode} (headers rejected?)');
        throw const ServerException('imdb_unavailable');
      }
      // The body always carries an `extensions` "entitlements … DENY" note;
      // the data still comes back, so only `data` is read.
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      return body is Map<String, dynamic> ? body : <String, dynamic>{};
    } on ServerException {
      rethrow;
    } on TimeoutException {
      throw const ServerException('imdb_unavailable');
    } catch (_) {
      throw const ServerException('imdb_unavailable');
    }
  }

  /// A poster card, or null for kinds the app can't play (episodes, games,
  /// shorts, podcasts…) and for stub entries with neither a poster nor a rating.
  ImdbTitleCard? _parseCard(Map<String, dynamic>? node) {
    if (node == null) return null;
    final id = node['id'];
    final name = _map(node['titleText'])?['text'];
    if (id is! String || id.isEmpty || name is! String || name.isEmpty) return null;

    final type = _map(node['titleType'])?['id'];
    final isSeries = _seriesTypes.contains(type);
    if (!isSeries && !_movieTypes.contains(type)) return null;

    final rating = _asDouble(_map(node['ratingsSummary'])?['aggregateRating']);
    final poster = _map(node['primaryImage'])?['url'];
    if (rating == null && poster is! String) return null;

    return ImdbTitleCard(
      id: id,
      name: name,
      isSeries: isSeries,
      year: _asInt(_map(node['releaseYear'])?['year']),
      rating: rating,
      poster: resizePoster(poster is String ? poster : null),
      genres: _genres(node),
    );
  }

  ImdbCastMember? _parseCast(Map<String, dynamic>? node) {
    final name = _map(node?['name']);
    final id = name?['id'];
    final text = _map(name?['nameText'])?['text'];
    if (id is! String || id.isEmpty || text is! String || text.isEmpty) return null;

    final image = _map(name?['primaryImage']);
    final url = image?['url'];
    String? character;
    final characters = node?['characters'];
    if (characters is List && characters.isNotEmpty) {
      final first = _map(characters.first)?['name'];
      if (first is String && first.isNotEmpty) character = first;
    }
    return ImdbCastMember(
      id: id,
      name: text,
      photo: resizePhoto(
        url is String ? url : null,
        width: _asInt(image?['width']),
        height: _asInt(image?['height']),
      ),
      character: character,
    );
  }

  static List<String> _genres(Map<String, dynamic>? node) {
    final out = <String>[];
    final list = _map(node?['genres'])?['genres'];
    if (list is List) {
      for (final g in list) {
        final text = _map(g)?['text'];
        if (text is String && text.isNotEmpty) out.add(text);
      }
    }
    return out;
  }

  /// Everything from `._V1_` to the extension is Amazon's transform segment.
  /// Only that part is replaced: the id before it must stay byte-for-byte
  /// (some end in `@@`, and collapsing that to one `@` is a 404).
  static final _transform = RegExp(r'\._V1_[^/]*(\.[A-Za-z]+)$');

  static String? _resize(String? url, String spec) {
    if (url == null || url.isEmpty) return null;
    return url.replaceFirstMapped(_transform, (m) => '._V1_${spec}_${m[1]}');
  }

  /// Poster scaled to 300 px wide (cards are ~120 logical px). Unrecognised
  /// urls are returned untouched.
  static String? resizePoster(String? url) => _resize(url, 'QL75_UX300');

  /// Head-shot scaled so its SHORT side is 140 px, keeping the aspect ratio, so
  /// a round avatar cropping it with `BoxFit.cover` never has to upscale:
  /// portrait (and unknown) → 140 wide, landscape → 140 tall.
  static String? resizePhoto(String? url, {int? width, int? height}) {
    final landscape = width != null && height != null && width > height;
    return _resize(url, landscape ? 'QL75_UY140' : 'QL75_UX140');
  }

  static Map<String, dynamic>? _map(dynamic v) => v is Map<String, dynamic> ? v : null;

  static Iterable<Map<String, dynamic>> _edges(dynamic connection) {
    final edges = _map(connection)?['edges'];
    return edges is List ? edges.whereType<Map<String, dynamic>>() : const [];
  }

  static int? _asInt(dynamic v) =>
      v is int ? v : (v is num ? v.toInt() : (v is String ? int.tryParse(v) : null));

  static double? _asDouble(dynamic v) =>
      v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);
}
