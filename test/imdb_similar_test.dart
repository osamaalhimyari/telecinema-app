import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:watch_aprty_app/core/errors/exceptions.dart';
import 'package:watch_aprty_app/core/localization/app_localizations.dart';
import 'package:watch_aprty_app/core/localization/lang/ar_ar.dart';
import 'package:watch_aprty_app/core/localization/translation_keys.dart';
import 'package:watch_aprty_app/features/imdb/data/imdb_similar_datasource.dart';
import 'package:watch_aprty_app/features/imdb/domain/entities/imdb_cast_member.dart';
import 'package:watch_aprty_app/features/imdb/domain/entities/imdb_similar_result.dart';
import 'package:watch_aprty_app/features/imdb/domain/entities/imdb_title_card.dart';
import 'package:watch_aprty_app/features/imdb/domain/imdb_similar_ranker.dart';
import 'package:watch_aprty_app/features/imdb/presentation/bloc/imdb_similar/imdb_similar_cubit.dart';
import 'package:watch_aprty_app/features/imdb/presentation/bloc/imdb_similar/imdb_similar_state.dart';
import 'package:watch_aprty_app/features/imdb/presentation/widgets/imdb_similar_section.dart';

// Captured from api.graphql.imdb.com for Breaking Bad (tt0903747) and trimmed
// to 5 cast members and 7 similar titles. The entries whose ids start with
// `tt99` / `nm99`, and the repeated tt0903747, are SYNTHETIC: they were added
// by hand to cover what the live answer happened not to contain (dropped
// kinds, stubs, missing poster / year / photo, a nameless credit).
const _overviewJson = r'''
{"data":{"title":{"titleType":{"id":"tvSeries"},"genres":{"genres":[{"text":"Crime"},{"text":"Drama"},{"text":"Thriller"}]},"ratingsSummary":{"aggregateRating":9.5},
"credits":{"edges":[
{"node":{"name":{"id":"nm0186505","nameText":{"text":"Bryan Cranston"},"primaryImage":{"url":"https://m.media-amazon.com/images/M/MV5BMTA2NjEyMTY4MTVeQTJeQWpwZ15BbWU3MDQ5NDAzNDc@._V1_.jpg","width":1369,"height":2048}},"characters":[{"name":"Walter White"}]}},
{"node":{"name":{"id":"nm0348152","nameText":{"text":"Anna Gunn"},"primaryImage":{"url":"https://m.media-amazon.com/images/M/MV5BMTU0NTk3MDQ3OV5BMl5BanBnXkFtZTcwNDY3NzQ4Mg@@._V1_.jpg","width":280,"height":400}},"characters":[{"name":"Skyler White"}]}},
{"node":{"name":{"id":"nm0666739","nameText":{"text":"Aaron Paul"},"primaryImage":{"url":"https://m.media-amazon.com/images/M/MV5BMTY1OTY5NjI5NV5BMl5BanBnXkFtZTcwODA4MjM0OA@@._V1_.jpg","width":681,"height":1024}},"characters":[{"name":"Jesse Pinkman"}]}},
{"node":{"name":{"id":"nm0606487","nameText":{"text":"Dean Norris"},"primaryImage":{"url":"https://m.media-amazon.com/images/M/MV5BZDVhMDliNGMtMmViMi00MDMwLTk5YzctNDg1NGExNWI2ZDQ1XkEyXkFqcGc@._V1_.jpg","width":4500,"height":3000}},"characters":[{"name":"Hank Schrader"}]}},
{"node":{"name":{"id":"nm0184086","nameText":{"text":"Christopher Cousins"},"primaryImage":{"url":"https://m.media-amazon.com/images/M/MV5BMTYyMTAwMzE4Ml5BMl5BanBnXkFtZTgwOTQ5MDk3MTE@._V1_CR0,0,120,180_.jpg","width":120,"height":180}},"characters":[{"name":"Ted Beneke"}]}},
{"node":{"name":{"id":"nm9900001","nameText":{"text":"Synthetic Actor"},"primaryImage":null},"characters":null}},
{"node":{"name":{"id":"nm9900002","nameText":null,"primaryImage":null},"characters":[]}}
]},
"moreLikeThisTitles":{"edges":[
{"node":{"id":"tt3032476","titleText":{"text":"Better Call Saul"},"titleType":{"id":"tvSeries"},"releaseYear":{"year":2015},"ratingsSummary":{"aggregateRating":9,"voteCount":883836},"primaryImage":{"url":"https://m.media-amazon.com/images/M/MV5BMGY4MWIyMzAtMTA1OS00NDc3LWE2ZTktMTQ4NTZmZjIxZjgxXkEyXkFqcGc@._V1_.jpg"},"genres":{"genres":[{"text":"Crime"},{"text":"Drama"}]},"credits":{"edges":[{"node":{"name":{"id":"nm0644022"}}},{"node":{"name":{"id":"nm0052186"}}},{"node":{"name":{"id":"nm0781533"}}},{"node":{"name":{"id":"nm0264579"}}},{"node":{"name":{"id":"nm3103126"}}},{"node":{"name":{"id":"nm0002064"}}}]}}},
{"node":{"id":"tt9243946","titleText":{"text":"El Camino"},"titleType":{"id":"movie"},"releaseYear":{"year":2019},"ratingsSummary":{"aggregateRating":7.3,"voteCount":358357},"primaryImage":{"url":"https://m.media-amazon.com/images/M/MV5BYTYxMjI2YzUtODQ5Mi00M2JmLTlmNzItOTlkM2MyM2ExM2RlXkEyXkFqcGc@._V1_.jpg"},"genres":{"genres":[{"text":"Crime"},{"text":"Drama"},{"text":"Thriller"}]},"credits":{"edges":[{"node":{"name":{"id":"nm0666739"}}},{"node":{"name":{"id":"nm0052186"}}},{"node":{"name":{"id":"nm2804503"}}},{"node":{"name":{"id":"nm1889973"}}},{"node":{"name":{"id":"nm0856086"}}},{"node":{"name":{"id":"nm0669071"}}}]}}},
{"node":{"id":"tt0141842","titleText":{"text":"The Sopranos"},"titleType":{"id":"tvSeries"},"releaseYear":{"year":1999},"ratingsSummary":{"aggregateRating":9.2,"voteCount":610200},"primaryImage":{"url":"https://m.media-amazon.com/images/M/MV5BZjYwNWQwOTMtMzYwOS00NTcxLWFhNTYtNGQ4YjdmYTcyNDFkXkEyXkFqcGc@._V1_.jpg"},"genres":{"genres":[{"text":"Crime"},{"text":"Drama"}]},"credits":{"edges":[{"node":{"name":{"id":"nm0001254"}}},{"node":{"name":{"id":"nm0000966"}}},{"node":{"name":{"id":"nm0004908"}}},{"node":{"name":{"id":"nm0408284"}}},{"node":{"name":{"id":"nm0156940"}}},{"node":{"name":{"id":"nm0005523"}}}]}}},
{"node":{"id":"tt0185906","titleText":{"text":"Band of Brothers"},"titleType":{"id":"tvMiniSeries"},"releaseYear":{"year":2001},"ratingsSummary":{"aggregateRating":9.4,"voteCount":616485},"primaryImage":{"url":"https://m.media-amazon.com/images/M/MV5BYjdlNGJlYjQtMDU2Mi00ZjA1LWEwYzgtYzlmNDM5MmE1ZGUwXkEyXkFqcGc@._V1_.jpg"},"genres":{"genres":[{"text":"Action"},{"text":"Drama"},{"text":"History"},{"text":"War"}]},"credits":{"edges":[{"node":{"name":{"id":"nm0342241"}}},{"node":{"name":{"id":"nm0507073"}}},{"node":{"name":{"id":"nm0515296"}}},{"node":{"name":{"id":"nm0853169"}}},{"node":{"name":{"id":"nm0005531"}}},{"node":{"name":{"id":"nm0950186"}}}]}}},
{"node":{"id":"tt0412142","titleText":{"text":"House"},"titleType":{"id":"tvSeries"},"releaseYear":{"year":2004},"ratingsSummary":{"aggregateRating":8.7,"voteCount":605667},"primaryImage":{"url":"https://m.media-amazon.com/images/M/MV5BMjgxYjAwNmMtYTAwZC00YmQxLWJlOTMtMWM0NGJmNDE0YmI2XkEyXkFqcGc@._V1_.jpg"},"genres":{"genres":[{"text":"Drama"}]},"credits":{"edges":[{"node":{"name":{"id":"nm0491402"}}},{"node":{"name":{"id":"nm0000494"}}},{"node":{"name":{"id":"nm0004898"}}},{"node":{"name":{"id":"nm0817980"}}},{"node":{"name":{"id":"nm0249046"}}},{"node":{"name":{"id":"nm0075061"}}}]}}},
{"node":{"id":"tt3190448","titleText":{"text":"Metástasis"},"titleType":{"id":"tvSeries"},"releaseYear":{"year":2014},"ratingsSummary":{"aggregateRating":2.6,"voteCount":5470},"primaryImage":{"url":"https://m.media-amazon.com/images/M/MV5BZjQ0Y2YyOGQtODI2MS00YmVlLWIwZjQtZDBjOWU2YzdlMTNlXkEyXkFqcGc@._V1_.jpg"},"genres":{"genres":[{"text":"Crime"},{"text":"Drama"},{"text":"Thriller"}]},"credits":{"edges":[{"node":{"name":{"id":"nm0874197"}}},{"node":{"name":{"id":"nm1426855"}}},{"node":{"name":{"id":"nm0721417"}}},{"node":{"name":{"id":"nm1397476"}}},{"node":{"name":{"id":"nm6523018"}}},{"node":{"name":{"id":"nm0033042"}}}]}}},
{"node":{"id":"tt30207787","titleText":{"text":"Breaking Bad: Chicks 'n' Guns"},"titleType":{"id":"video"},"releaseYear":{"year":2013},"ratingsSummary":{"aggregateRating":7.3,"voteCount":62},"primaryImage":{"url":"https://m.media-amazon.com/images/M/MV5BNDBiNzM2OTUtMTQ1Ny00ZDI3LTg5NjAtYTk4YWNmMDk4MDA4XkEyXkFqcGc@._V1_.jpg"},"genres":{"genres":[{"text":"Short"},{"text":"Drama"}]},"credits":{"edges":[{"node":{"name":{"id":"nm1889973"}}},{"node":{"name":{"id":"nm2628347"}}},{"node":{"name":{"id":"nm0644022"}}},{"node":{"name":{"id":"nm0666739"}}}]}}},
{"node":{"id":"tt9900001","titleText":{"text":"Synthetic: episode"},"titleType":{"id":"tvEpisode"},"releaseYear":{"year":2010},"ratingsSummary":{"aggregateRating":9.0,"voteCount":0},"primaryImage":{"url":"https://m.media-amazon.com/images/M/synthetic@._V1_.jpg"},"genres":{"genres":[{"text":"Drama"}]},"credits":{"edges":[]}}},
{"node":{"id":"tt9900002","titleText":{"text":"Synthetic: game"},"titleType":{"id":"videoGame"},"releaseYear":{"year":2011},"ratingsSummary":{"aggregateRating":8.0,"voteCount":0},"primaryImage":{"url":"https://m.media-amazon.com/images/M/synthetic@._V1_.jpg"},"genres":{"genres":[{"text":"Crime"}]},"credits":{"edges":[]}}},
{"node":{"id":"tt9900003","titleText":{"text":"Synthetic: stub"},"titleType":{"id":"movie"},"releaseYear":null,"ratingsSummary":{"aggregateRating":null,"voteCount":0},"primaryImage":null,"genres":{"genres":[]},"credits":{"edges":[]}}},
{"node":{"id":"tt9900004","titleText":{"text":"Synthetic: rated, no poster"},"titleType":{"id":"movie"},"releaseYear":null,"ratingsSummary":{"aggregateRating":6.0,"voteCount":0},"primaryImage":null,"genres":{"genres":[]},"credits":{"edges":[]}}},
{"node":{"id":"tt0903747","titleText":{"text":"Breaking Bad"},"titleType":{"id":"tvSeries"},"releaseYear":{"year":2008},"ratingsSummary":{"aggregateRating":9.5,"voteCount":0},"primaryImage":{"url":"https://m.media-amazon.com/images/M/synthetic@._V1_.jpg"},"genres":{"genres":[{"text":"Crime"},{"text":"Drama"},{"text":"Thriller"}]},"credits":{"edges":[]}}}
]}}},
"extensions":{"entitlements":{"fields":{},"inUse":true}}}
''';

// Captured for "credited to Bryan Cranston AND Aaron Paul", trimmed to three
// titles. tt9900005 (a podcast) is SYNTHETIC.
const _byActorsJson = r'''
{"data":{"advancedTitleSearch":{"edges":[
{"node":{"title":{"id":"tt0903747","titleText":{"text":"Breaking Bad"},"titleType":{"id":"tvSeries"},"releaseYear":{"year":2008},"ratingsSummary":{"aggregateRating":9.5,"voteCount":2718249},"primaryImage":{"url":"https://m.media-amazon.com/images/M/MV5BMzU5ZGYzNmQtMTdhYy00OGRiLTg0NmQtYjVjNzliZTg1ZGE4XkEyXkFqcGc@._V1_.jpg"},"genres":{"genres":[{"text":"Crime"},{"text":"Drama"},{"text":"Thriller"}]}}}},
{"node":{"title":{"id":"tt3032476","titleText":{"text":"Better Call Saul"},"titleType":{"id":"tvSeries"},"releaseYear":{"year":2015},"ratingsSummary":{"aggregateRating":9,"voteCount":883836},"primaryImage":{"url":"https://m.media-amazon.com/images/M/MV5BMGY4MWIyMzAtMTA1OS00NDc3LWE2ZTktMTQ4NTZmZjIxZjgxXkEyXkFqcGc@._V1_.jpg"},"genres":{"genres":[{"text":"Crime"},{"text":"Drama"}]}}}},
{"node":{"title":{"id":"tt9243946","titleText":{"text":"El Camino"},"titleType":{"id":"movie"},"releaseYear":{"year":2019},"ratingsSummary":{"aggregateRating":7.3,"voteCount":358357},"primaryImage":{"url":"https://m.media-amazon.com/images/M/MV5BYTYxMjI2YzUtODQ5Mi00M2JmLTlmNzItOTlkM2MyM2ExM2RlXkEyXkFqcGc@._V1_.jpg"},"genres":{"genres":[{"text":"Crime"},{"text":"Drama"},{"text":"Thriller"}]}}}},
{"node":{"title":{"id":"tt9900005","titleText":{"text":"Synthetic: podcast"},"titleType":{"id":"podcastSeries"},"releaseYear":{"year":2020},"ratingsSummary":{"aggregateRating":7.0,"voteCount":0},"primaryImage":{"url":"https://m.media-amazon.com/images/M/synthetic@._V1_.jpg"},"genres":{"genres":[]}}}}
]}},
"extensions":{"entitlements":{"fields":{"Query.advancedTitleSearch":"DENY"},"inUse":true}}}
''';

http.Response _json(String body, [int status = 200]) => http.Response.bytes(
  utf8.encode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

ImdbTitleCard _card(
  String id, {
  bool isSeries = true,
  double? rating,
  List<String> genres = const [],
}) => ImdbTitleCard(id: id, name: id, isSeries: isSeries, rating: rating, genres: genres);

ImdbSimilarCandidate _cand(
  String id, {
  bool isSeries = true,
  double? rating,
  List<String> genres = const [],
  Set<String> cast = const {},
}) => ImdbSimilarCandidate(
  card: _card(id, isSeries: isSeries, rating: rating, genres: genres),
  castIds: cast,
);

/// Hand-rolled fake: the overview answers at once, each actor search hangs
/// until the test completes it, so response order is under the test's control.
class _FakeSource implements ImdbSimilarDataSource {
  _FakeSource(this.overview);

  final ImdbSimilarResult? overview;
  final calls = <List<String>>[];
  final pending = <Completer<List<ImdbTitleCard>>>[];
  int overviewCalls = 0;

  @override
  Future<ImdbSimilarResult> fetchOverview(String imdbId) async {
    overviewCalls++;
    if (overview == null) throw const ServerException('imdb_unavailable');
    return overview!;
  }

  @override
  Future<List<ImdbTitleCard>> fetchByActors(List<String> nameIds) {
    calls.add(List.of(nameIds));
    final c = Completer<List<ImdbTitleCard>>();
    pending.add(c);
    return c.future;
  }
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

/// Lets the cubit emit and the section rebuild (the spinner never settles).
Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

void main() {
  group('ImdbSimilarDataSource parsing', () {
    late http.Request sent;
    late ImdbSimilarDataSourceImpl source;

    void serve(String body, [int status = 200]) {
      source = ImdbSimilarDataSourceImpl(
        MockClient((req) async {
          sent = req;
          return _json(body, status);
        }),
      );
    }

    test('overview: sends the id with the required headers', () async {
      serve(_overviewJson);
      await source.fetchOverview('tt0903747');

      expect(sent.url.toString(), 'https://api.graphql.imdb.com/');
      expect(sent.headers['x-imdb-client-name'], 'telecinema-app');
      final body = jsonDecode(sent.body) as Map<String, dynamic>;
      expect(body['variables'], {'id': 'tt0903747'});
      expect(body['query'], contains('moreLikeThisTitles'));
    });

    test('overview: the title itself', () async {
      serve(_overviewJson);
      final r = await source.fetchOverview('tt0903747');

      expect(r.isSeries, isTrue);
      expect(r.genres, ['Crime', 'Drama', 'Thriller']);
      expect(r.rating, 9.5);
    });

    test('overview: cast with characters and photos sized by their short side', () async {
      serve(_overviewJson);
      final cast = (await source.fetchOverview('tt0903747')).cast;

      // The nameless credit (nm9900002) is dropped.
      expect(cast.map((c) => c.id), [
        'nm0186505',
        'nm0348152',
        'nm0666739',
        'nm0606487',
        'nm0184086',
        'nm9900001',
      ]);
      expect(cast.first.name, 'Bryan Cranston');
      expect(cast.first.character, 'Walter White');
      // Portrait → 140 px wide.
      expect(
        cast.first.photo,
        'https://m.media-amazon.com/images/M/MV5BMTA2NjEyMTY4MTVeQTJeQWpwZ15BbWU3MDQ5NDAzNDc@._V1_QL75_UX140_.jpg',
      );
      // An id ending in `@@` keeps both (one `@` is a 404 on the CDN).
      expect(
        cast[1].photo,
        'https://m.media-amazon.com/images/M/MV5BMTU0NTk3MDQ3OV5BMl5BanBnXkFtZTcwNDY3NzQ4Mg@@._V1_QL75_UX140_.jpg',
      );
      // Landscape (4500x3000) → 140 px tall, so the circle crop isn't upscaled.
      expect(cast[3].photo, endsWith('XkEyXkFqcGc@._V1_QL75_UY140_.jpg'));
      // A url that already carries a crop transform has it replaced.
      expect(cast[4].photo, endsWith('OTQ5MDk3MTE@._V1_QL75_UX140_.jpg'));
      // No photo and no character on IMDb.
      expect(cast[5].photo, isNull);
      expect(cast[5].character, isNull);
    });

    test('overview: title kinds are mapped, unplayable kinds and stubs dropped', () async {
      serve(_overviewJson);
      final r = await source.fetchOverview('tt0903747');
      final byId = {for (final c in r.candidates) c.card.id: c};

      // Dropped: tt9900001 (tvEpisode), tt9900002 (videoGame), tt9900003 (a
      // movie with neither poster nor rating), tt0903747 (the title itself).
      expect(byId.keys, [
        'tt3032476',
        'tt9243946',
        'tt0141842',
        'tt0185906',
        'tt0412142',
        'tt3190448',
        'tt30207787',
        'tt9900004',
      ]);

      expect(byId['tt3032476']!.card.isSeries, isTrue); // tvSeries
      expect(byId['tt0185906']!.card.isSeries, isTrue); // tvMiniSeries
      expect(byId['tt9243946']!.card.isSeries, isFalse); // movie
      expect(byId['tt30207787']!.card.isSeries, isFalse); // video

      final saul = byId['tt3032476']!;
      expect(saul.card.name, 'Better Call Saul');
      expect(saul.card.year, 2015);
      expect(saul.card.rating, 9.0);
      expect(saul.card.genres, ['Crime', 'Drama']);
      expect(
        saul.card.poster,
        'https://m.media-amazon.com/images/M/MV5BMGY4MWIyMzAtMTA1OS00NDc3LWE2ZTktMTQ4NTZmZjIxZjgxXkEyXkFqcGc@._V1_QL75_UX300_.jpg',
      );
      expect(saul.castIds, contains('nm0644022'));
      expect(saul.castIds, hasLength(6));

      // Rated but no poster and no year: kept, with nulls.
      final bare = byId['tt9900004']!.card;
      expect(bare.poster, isNull);
      expect(bare.year, isNull);
      expect(bare.rating, 6.0);
    });

    test('overview: the real answer ranks as the rules say', () async {
      serve(_overviewJson);
      final r = await source.fetchOverview('tt0903747');
      final ranked = rankSimilarTitles(
        genres: r.genres,
        castIds: {for (final c in r.cast) c.id},
        rating: r.rating,
        isSeries: r.isSeries!,
        candidates: r.candidates,
      );

      expect(ranked.map((c) => c.name), [
        'El Camino', // all 3 genres + Aaron Paul
        'The Sopranos', // 2 genres, 9.2
        'Better Call Saul', // 2 genres, 9.0
        'Metástasis', // all 3 genres but rated 2.6
        'Band of Brothers', // 1 genre, 9.4
        'House', // 1 genre, 8.7
        "Breaking Bad: Chicks 'n' Guns", // 1 genre + Aaron Paul, 7.3, not a series
        'Synthetic: rated, no poster', // nothing shared
      ]);
    });

    test('overview: unknown id gives an empty result', () async {
      serve('{"data":{"title":null}}');
      final r = await source.fetchOverview('tt0000000');
      expect(r.cast, isEmpty);
      expect(r.candidates, isEmpty);
      expect(r.isSeries, isNull);
    });

    test('by actors: sends every id and skips talk shows', () async {
      serve(_byActorsJson);
      await source.fetchByActors(['nm0186505', 'nm0666739']);

      final c = (jsonDecode(sent.body) as Map<String, dynamic>)['variables']['c'];
      expect(c['creditedNameConstraint'], {
        'allNameIds': ['nm0186505', 'nm0666739'],
      });
      expect(c['titleTypeConstraint'], {
        'anyTitleTypeIds': ['movie', 'tvSeries', 'tvMiniSeries', 'tvMovie'],
      });
      expect(c['genreConstraint']['excludeGenreIds'], contains('Talk-Show'));
    });

    test('by actors: parses cards in the order returned, dropping other kinds', () async {
      serve(_byActorsJson);
      final titles = await source.fetchByActors(['nm0186505', 'nm0666739']);

      // tt9900005 (podcastSeries) is dropped.
      expect(titles.map((t) => t.id), ['tt0903747', 'tt3032476', 'tt9243946']);
      expect(titles[0].isSeries, isTrue);
      expect(titles[2].isSeries, isFalse);
      expect(titles[2].year, 2019);
      expect(titles[2].rating, 7.3);
      expect(titles[2].poster, endsWith('@._V1_QL75_UX300_.jpg'));
    });

    test('by actors: no ids means no request', () async {
      var hit = false;
      source = ImdbSimilarDataSourceImpl(
        MockClient((_) async {
          hit = true;
          return _json('{}');
        }),
      );
      expect(await source.fetchByActors([]), isEmpty);
      expect(hit, isFalse);
    });

    test('failures surface as imdb_unavailable', () async {
      Matcher unavailable() => throwsA(
        isA<ServerException>().having((e) => e.message, 'message', 'imdb_unavailable'),
      );

      serve('<html>Forbidden</html>', 403);
      await expectLater(source.fetchOverview('tt0903747'), unavailable());

      serve('not json');
      await expectLater(source.fetchByActors(['nm0186505']), unavailable());

      source = ImdbSimilarDataSourceImpl(
        MockClient((_) async => throw http.ClientException('offline')),
      );
      await expectLater(source.fetchOverview('tt0903747'), unavailable());
    });

    test('image helpers leave unrecognised urls alone', () {
      expect(ImdbSimilarDataSourceImpl.resizePoster(null), isNull);
      expect(
        ImdbSimilarDataSourceImpl.resizePoster('https://example.test/poster.jpg'),
        'https://example.test/poster.jpg',
      );
      expect(
        ImdbSimilarDataSourceImpl.resizePhoto('https://x.test/a@._V1_.png'),
        'https://x.test/a@._V1_QL75_UX140_.png',
      );
    });
  });

  group('rankSimilarTitles', () {
    List<String> rank(
      List<ImdbSimilarCandidate> candidates, {
      List<String> genres = const ['Crime', 'Drama', 'Thriller'],
      Set<String> cast = const {'a', 'b', 'c', 'd'},
      double? rating = 8.0,
      bool isSeries = true,
    }) => [
      for (final c in rankSimilarTitles(
        genres: genres,
        castIds: cast,
        rating: rating,
        isSeries: isSeries,
        candidates: candidates,
      ))
        c.id,
    ];

    test('more shared genres wins, even against a better rating and shared cast', () {
      expect(
        rank([
          _cand('one', genres: ['Drama'], rating: 9.9, cast: {'a'}),
          _cand('all', genres: ['Thriller', 'Crime', 'Drama'], rating: 6.0),
          _cand('two', genres: ['Crime', 'Drama'], rating: 8.0),
        ]),
        ['all', 'two', 'one'],
      );
    });

    test('genres compare case-insensitively', () {
      expect(
        rank([
          _cand('none', genres: ['Comedy'], rating: 8.0),
          _cand('match', genres: ['crime'], rating: 8.0),
        ]),
        ['match', 'none'],
      );
    });

    test('with equal genres, more shared cast wins', () {
      expect(
        rank([
          _cand('none', genres: ['Drama'], rating: 8.0),
          _cand('two', genres: ['Drama'], rating: 8.0, cast: {'a', 'b', 'z'}),
          _cand('one', genres: ['Drama'], rating: 8.0, cast: {'c'}),
        ]),
        ['two', 'one', 'none'],
      );
    });

    test('shared cast is capped at three', () {
      expect(
        similarityScore(
          wanted: const {},
          castIds: const {'a', 'b', 'c', 'd'},
          rating: null,
          isSeries: true,
          candidate: _cand('x', cast: {'a', 'b', 'c', 'd'}),
        ),
        similarityScore(
          wanted: const {},
          castIds: const {'a', 'b', 'c', 'd'},
          rating: null,
          isSeries: true,
          candidate: _cand('y', cast: {'a', 'b', 'c'}),
        ),
      );
    });

    test('with equal genres and cast, the closer rating wins', () {
      expect(
        rank([
          _cand('far', genres: ['Drama'], rating: 5.0),
          _cand('near', genres: ['Drama'], rating: 7.6),
          _cand('unrated', genres: ['Drama']),
        ]),
        ['near', 'far', 'unrated'],
      );
    });

    test('equally close ratings: the higher one wins', () {
      expect(
        rank([
          _cand('below', genres: ['Drama'], rating: 7.5),
          _cand('above', genres: ['Drama'], rating: 8.5),
        ]),
        ['above', 'below'],
      );
    });

    test('same kind is preferred when everything else is equal', () {
      final list = [
        _cand('movie', genres: ['Drama'], rating: 8.0, isSeries: false),
        _cand('series', genres: ['Drama'], rating: 8.0),
      ];
      expect(rank(list), ['series', 'movie']);
      expect(rank(list, isSeries: false), ['movie', 'series']);
    });

    test('ties keep IMDb order, and the input list is not modified', () {
      final list = [
        _cand('first', genres: ['Drama'], rating: 8.0),
        _cand('second', genres: ['Drama'], rating: 8.0),
        _cand('third', genres: ['Drama'], rating: 8.0),
      ];
      expect(rank(list), ['first', 'second', 'third']);
      expect(rank(list), ['first', 'second', 'third']);
      expect(list.map((c) => c.card.id), ['first', 'second', 'third']);
    });

    test('a title with no genres and no rating still ranks by cast then rating', () {
      expect(
        rank(
          [
            _cand('low', rating: 6.0),
            _cand('high', rating: 9.0),
            _cand('cast', rating: 6.0, cast: {'a'}),
          ],
          genres: const [],
          rating: null,
        ),
        ['cast', 'high', 'low'],
      );
    });
  });

  group('ImdbSimilarCubit', () {
    const cast = [
      ImdbCastMember(id: 'nm2', name: 'Two'),
      ImdbCastMember(id: 'nm1', name: 'One'),
      ImdbCastMember(id: 'nm3', name: 'Three'),
    ];
    final overview = ImdbSimilarResult(
      isSeries: true,
      genres: const ['Drama'],
      rating: 8.0,
      cast: cast,
      candidates: [
        _cand('ttLow', genres: ['Comedy'], rating: 8.0),
        _cand('ttHigh', genres: ['Drama'], rating: 8.0),
      ],
    );

    late _FakeSource source;
    late ImdbSimilarCubit cubit;

    Future<void> open([ImdbSimilarResult? result]) async {
      source = _FakeSource(result ?? overview);
      cubit = ImdbSimilarCubit(imdbId: 'ttSelf', isSeries: true, datasource: source);
      await _settle();
    }

    tearDown(() => cubit.close());

    test('opens with the cast and the re-ranked similar list', () async {
      source = _FakeSource(overview);
      cubit = ImdbSimilarCubit(imdbId: 'ttSelf', isSeries: true, datasource: source);
      expect(cubit.state.status, ImdbSimilarStatus.loading);
      await _settle();

      expect(cubit.state.status, ImdbSimilarStatus.ready);
      expect(cubit.state.cast, cast);
      expect(cubit.state.titles.map((t) => t.id), ['ttHigh', 'ttLow']);
      expect(cubit.state.hasFilter, isFalse);
      expect(cubit.state.isEmpty, isFalse);
      expect(source.calls, isEmpty);
    });

    test('a failed load collapses the section', () async {
      source = _FakeSource(null);
      cubit = ImdbSimilarCubit(imdbId: 'ttSelf', isSeries: true, datasource: source);
      await _settle();

      expect(cubit.state.status, ImdbSimilarStatus.failure);
      expect(cubit.state.isEmpty, isTrue);
    });

    test('nothing to show collapses the section; cast alone does not', () async {
      await open(const ImdbSimilarResult());
      expect(cubit.state.isEmpty, isTrue);
      await cubit.close();

      await open(const ImdbSimilarResult(cast: cast));
      expect(cubit.state.isEmpty, isFalse);
    });

    test('picking an actor asks for their titles and drops the current one', () async {
      await open();
      unawaited(cubit.toggleActor('nm2'));
      await _settle();

      expect(source.calls, [
        ['nm2'],
      ]);
      expect(cubit.state.selectedActorIds, ['nm2']);
      expect(cubit.state.filterLoading, isTrue);
      expect(cubit.state.titles, isEmpty);

      source.pending[0].complete([_card('ttSelf'), _card('ttA'), _card('ttB')]);
      await _settle();

      expect(cubit.state.filterLoading, isFalse);
      expect(cubit.state.titles.map((t) => t.id), ['ttA', 'ttB']);
      expect(cubit.state.selectedCast.map((c) => c.name), ['Two']);
    });

    test('several actors are sent together, sorted, whatever the tap order', () async {
      await open();
      unawaited(cubit.toggleActor('nm2'));
      source.pending[0].complete([_card('ttA')]);
      await _settle();
      unawaited(cubit.toggleActor('nm1'));
      await _settle();

      expect(source.calls.last, ['nm1', 'nm2']);
      // The header keeps the order they were tapped in.
      expect(cubit.state.selectedCast.map((c) => c.name), ['Two', 'One']);
    });

    test('a set already fetched is served from the cache', () async {
      await open();
      unawaited(cubit.toggleActor('nm1'));
      source.pending[0].complete([_card('ttA')]);
      await _settle();
      unawaited(cubit.toggleActor('nm2'));
      source.pending[1].complete([_card('ttAB')]);
      await _settle();
      expect(source.calls, hasLength(2));

      // Back to {nm1}: instant, no request, no spinner.
      await cubit.toggleActor('nm2');
      expect(source.calls, hasLength(2));
      expect(cubit.state.filterLoading, isFalse);
      expect(cubit.state.titles.map((t) => t.id), ['ttA']);

      // {nm1, nm2} again, built in the other order: same cache entry.
      await cubit.toggleActor('nm1'); // none
      unawaited(cubit.toggleActor('nm2')); // {nm2}: new, one request
      source.pending[2].complete([_card('ttB')]);
      await _settle();
      await cubit.toggleActor('nm1'); // {nm2, nm1}: cached
      expect(source.calls, [
        ['nm1'],
        ['nm1', 'nm2'],
        ['nm2'],
      ]);
      expect(cubit.state.selectedActorIds, ['nm2', 'nm1']);
      expect(cubit.state.titles.map((t) => t.id), ['ttAB']);
    });

    test('a stale response does not replace the latest selection', () async {
      await open();
      unawaited(cubit.toggleActor('nm1')); // request 0: {nm1}
      await _settle();
      unawaited(cubit.toggleActor('nm2')); // request 1: {nm1, nm2}
      await _settle();
      expect(source.calls, hasLength(2));

      // The older request answers late: the newer one is still on screen.
      source.pending[0].complete([_card('ttOld')]);
      await _settle();
      expect(cubit.state.selectedActorIds, ['nm1', 'nm2']);
      expect(cubit.state.filterLoading, isTrue);
      expect(cubit.state.titles, isEmpty);

      source.pending[1].complete([_card('ttNew')]);
      await _settle();
      expect(cubit.state.filterLoading, isFalse);
      expect(cubit.state.titles.map((t) => t.id), ['ttNew']);

      // The late answer was still kept for its own set.
      await cubit.toggleActor('nm2');
      expect(source.calls, hasLength(2));
      expect(cubit.state.titles.map((t) => t.id), ['ttOld']);
    });

    test('responses arriving in reverse order end on the latest selection', () async {
      await open();
      unawaited(cubit.toggleActor('nm1'));
      await _settle();
      unawaited(cubit.toggleActor('nm2'));
      await _settle();

      source.pending[1].complete([_card('ttNew')]);
      await _settle();
      expect(cubit.state.filterLoading, isFalse);
      source.pending[0].complete([_card('ttOld')]);
      await _settle();

      expect(cubit.state.filterLoading, isFalse);
      expect(cubit.state.titles.map((t) => t.id), ['ttNew']);
    });

    test('clear restores the similar list without refetching', () async {
      await open();
      unawaited(cubit.toggleActor('nm1'));
      source.pending[0].complete([_card('ttA')]);
      await _settle();

      cubit.clearFilter();
      expect(cubit.state.hasFilter, isFalse);
      expect(cubit.state.titles.map((t) => t.id), ['ttHigh', 'ttLow']);
      expect(source.overviewCalls, 1);
      expect(source.calls, hasLength(1));
    });

    test('clear while loading hides the spinner and ignores the late answer', () async {
      await open();
      unawaited(cubit.toggleActor('nm1'));
      await _settle();
      expect(cubit.state.filterLoading, isTrue);

      cubit.clearFilter();
      expect(cubit.state.filterLoading, isFalse);
      source.pending[0].complete([_card('ttA')]);
      await _settle();

      expect(cubit.state.hasFilter, isFalse);
      expect(cubit.state.filterLoading, isFalse);
      expect(cubit.state.titles.map((t) => t.id), ['ttHigh', 'ttLow']);
    });

    test('deselecting the only actor restores the similar list', () async {
      await open();
      unawaited(cubit.toggleActor('nm1'));
      source.pending[0].complete([_card('ttA')]);
      await _settle();

      await cubit.toggleActor('nm1');
      expect(cubit.state.hasFilter, isFalse);
      expect(cubit.state.titles.map((t) => t.id), ['ttHigh', 'ttLow']);
    });

    test('a failed search shows nothing and is retried next time', () async {
      await open();
      unawaited(cubit.toggleActor('nm1'));
      await _settle();
      source.pending[0].completeError(const ServerException('imdb_unavailable'));
      await _settle();

      expect(cubit.state.filterLoading, isFalse);
      expect(cubit.state.titles, isEmpty);
      expect(cubit.state.titlesByActors, isEmpty);

      await cubit.toggleActor('nm1'); // off
      unawaited(cubit.toggleActor('nm1')); // on again → asks again
      await _settle();
      expect(source.calls, hasLength(2));
    });
  });

  group('ImdbSimilarSection', () {
    // No photos / posters, so nothing touches the network.
    final overview = ImdbSimilarResult(
      isSeries: true,
      genres: const ['Drama'],
      rating: 8.0,
      cast: const [
        ImdbCastMember(id: 'nm1', name: 'Bryan Cranston'),
        ImdbCastMember(id: 'nm2', name: 'Steven Michael Quezada With A Long Name'),
        ImdbCastMember(id: 'nm3', name: 'Aaron Paul'),
      ],
      candidates: [
        ImdbSimilarCandidate(
          card: const ImdbTitleCard(
            id: 'tt1',
            name: 'A Very Long Similar Title That Must Be Ellipsised',
            isSeries: true,
            year: 2015,
            rating: 9.0,
            genres: ['Drama'],
          ),
        ),
        _cand('tt2', rating: 7.0),
      ],
    );

    late _FakeSource source;
    final opened = <String>[];

    setUp(() {
      opened.clear();
      source = _FakeSource(overview);
      GetIt.instance.registerSingleton<ImdbSimilarDataSource>(source);
    });
    tearDown(() => GetIt.instance.unregister<ImdbSimilarDataSource>());

    Future<void> pump(WidgetTester tester, {bool rtl = false, double textScale = 1}) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            DefaultMaterialLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: child!,
            ),
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ImdbSimilarSection(
                imdbId: 'ttSelf',
                isSeries: true,
                onOpen: (t) => opened.add(t.id),
              ),
            ),
          ),
        ),
      );
      await _frames(tester);
    }

    Future<void> walkThrough(WidgetTester tester) async {
      expect(find.text('Cast'), findsOneWidget);
      expect(find.text('Similar titles'), findsOneWidget);
      expect(find.text('Clear'), findsNothing);
      expect(tester.takeException(), isNull);

      // Pick an actor: spinner, then that actor's titles.
      await tester.tap(find.text('Bryan Cranston'));
      await _frames(tester);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Titles with Bryan Cranston'), findsOneWidget);
      source.pending[0].complete([_card('ttA', rating: 8.1)]);
      await _frames(tester);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('ttA'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);

      await tester.tap(find.text('ttA'));
      expect(opened, ['ttA']);

      // A second actor with nothing in common.
      await tester.tap(find.text('Aaron Paul'));
      await _frames(tester);
      source.pending[1].complete([]);
      await _frames(tester);
      expect(find.text('Titles with Bryan Cranston and Aaron Paul'), findsOneWidget);
      expect(find.text('No titles found'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsNWidgets(2));

      await tester.tap(find.text('Clear'));
      await _frames(tester);
      expect(find.text('Similar titles'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsNothing);
      expect(tester.takeException(), isNull);
    }

    testWidgets('left-to-right, 360 px wide', (tester) async {
      await pump(tester);
      await walkThrough(tester);
    });

    testWidgets('right-to-left with large text does not overflow', (tester) async {
      await pump(tester, rtl: true, textScale: 1.6);
      await walkThrough(tester);
    });

    testWidgets('renders nothing while loading and when the load fails', (tester) async {
      GetIt.instance.unregister<ImdbSimilarDataSource>();
      GetIt.instance.registerSingleton<ImdbSimilarDataSource>(_FakeSource(null));
      await pump(tester);
      expect(find.text('Cast'), findsNothing);
      expect(find.text('Similar titles'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    test('every key has an Arabic string', () {
      for (final key in [
        TranslationKeys.imdbCastTitle,
        TranslationKeys.imdbSimilarTitle,
        TranslationKeys.imdbTitlesWith,
        TranslationKeys.imdbNamesAnd,
        TranslationKeys.imdbClearFilter,
        TranslationKeys.imdbNoTitlesFound,
      ]) {
        expect(arAr[key], isNotNull, reason: key);
      }
      expect(arAr[TranslationKeys.imdbTitlesWith], contains('{names}'));
    });
  });
}
