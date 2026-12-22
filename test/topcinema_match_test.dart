import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:watch_aprty_app/core/errors/exceptions.dart';
import 'package:watch_aprty_app/core/network/api_client.dart';
import 'package:watch_aprty_app/core/network/api_response.dart';
import 'package:watch_aprty_app/features/sources/data/datasources/sources_remote_datasource.dart';
import 'package:watch_aprty_app/features/topcinema/data/datasources/topcinema_remote_datasource.dart';
import 'package:watch_aprty_app/features/topcinema/data/topcinema_match.dart';
import 'package:watch_aprty_app/features/topcinema/data/topcinema_next_episode.dart';
import 'package:watch_aprty_app/features/topcinema/data/topcinema_scraper.dart';
import 'package:watch_aprty_app/features/topcinema/domain/entities/topcinema_candidate.dart';
import 'package:watch_aprty_app/features/topcinema/domain/entities/topcinema_host.dart';
import 'package:watch_aprty_app/features/topcinema/domain/entities/topcinema_series.dart';
import 'package:watch_aprty_app/features/topcinema/domain/entities/topcinema_source.dart';
import 'package:watch_aprty_app/logic/storage/key_value_storage.dart';

// "Which title is meant" (dune → Dune 2021, not Dune Part Three). The matching
// cases are the same as the server script's:
// watch-party/tests/unit/sources/topcinema_match.cases.mjs

const host = 'https://web6.topcinema.fan';
typedef Link = ({String raw, String dec});
Link page(String slug) => (raw: '$host/${Uri.encodeComponent(slug)}/', dec: '$host/$slug/');
Link film(String slug) => page('فيلم-$slug-مترجم-اون-لاين');
Link season(String slug, [String ord = 'الاول']) => (
  raw: '$host/series/${Uri.encodeComponent('مسلسل-$slug-الموسم-$ord-مترجم')}/',
  dec: '$host/series/مسلسل-$slug-الموسم-$ord-مترجم/',
);
Link episode(String slug, String ord, Object n) => page('مسلسل-$slug-الموسم-$ord-الحلقة-$n-مترجمة');

/// What the site's search for "dune" lists, in its order, after a homepage link.
final dune = [page('category/افلام-انمي-2'), film('dune-part-three-2026'), film('dune-part-two-2024'), film('dune-2021')];

TopcinemaRanking movies(List<Link> pages, String want, [String? year]) =>
    rankTopcinemaPages(pages, series: false, want: want, year: year);
TopcinemaRanking shows(List<Link> pages, String want, [String? year]) =>
    rankTopcinemaPages(pages, series: true, want: want, year: year);
List<String> titles(TopcinemaRanking r) => [for (final g in r.list) g.title];

String html(Iterable<Link> links) => [for (final l in links) '<a href="${l.raw}">x</a>'].join();

/// A fake site: the search answers [search]; only the urls in [pages] exist.
TopcinemaScraper site({required List<Link> search, Map<String, String> pages = const {}, List<String>? asked}) =>
    TopcinemaScraper(MockClient((r) async {
      asked?.add(Uri.decodeFull(r.url.toString()));
      if (r.url.queryParameters.containsKey('s')) return http.Response(html(search), 200, headers: _utf8);
      final body = pages[r.url.toString()];
      return body == null ? http.Response('', 404) : http.Response(body, 200, headers: _utf8);
    }));
const _utf8 = {'content-type': 'text/html; charset=utf-8'};

class _Api implements ApiClient {
  _Api({this.find, this.episodes, this.down = false});

  /// The server's answers; null = 404 (not found).
  final Map<String, dynamic>? find;
  final Map<String, dynamic>? episodes;
  final bool down;
  final posts = <(String, Map<String, dynamic>?)>[];
  final resolved = <String>[];

  @override
  Future<ApiResponse> get(String path, {Map<String, dynamic>? queryParameters}) async {
    final pageUrl = queryParameters?['pageUrl'] as String;
    resolved.add(Uri.decodeFull(pageUrl));
    return ApiResponse(success: true, data: {
      'sources': [
        {'quality': 'x', 'label': '1080p', 'url': 'https://cdn.test/${resolved.length}.mp4'},
      ],
    });
  }

  @override
  Future<ApiResponse> post(String path, {Map<String, dynamic>? data, Map<String, dynamic>? queryParameters}) async {
    posts.add((path, data));
    if (down) throw const ServerException('error_server', statusCode: 502);
    final answer = path.endsWith('/episodes') ? episodes : find;
    if (answer == null) throw const ServerException('topcinema_not_found', statusCode: 404);
    return ApiResponse(success: true, data: answer);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Storage implements KeyValueStorage {
  final Map<String, Object> m = {};
  @override
  String? getString(String key) => m[key] as String?;
  @override
  Future<void> setString(String key, String value) async => m[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Matcher choiceOf(List<String> titles) => throwsA(
  isA<TopcinemaChoiceNeeded>().having((e) => [for (final c in e.candidates) c.title], 'titles', titles),
);

void main() {
  group('rankTopcinemaPages', () {
    test('parseTopcinemaPage reads movie, season and episode urls', () {
      expect(parseTopcinemaPage(film('dune-2021').dec), (isSeries: false, slug: 'dune-2021', ord: null, episode: false));
      expect(parseTopcinemaPage('$host/فيلم-dune-2021-مترجم/'), (isSeries: false, slug: 'dune-2021', ord: null, episode: false));
      expect(parseTopcinemaPage(season('breaking-bad').dec), (isSeries: true, slug: 'breaking-bad', ord: 'الاول', episode: false));
      expect(parseTopcinemaPage('$host/series/مسلسل-chernobyl-مترجم/'), (isSeries: true, slug: 'chernobyl', ord: null, episode: false));
      expect(
        parseTopcinemaPage(episode('breaking-bad', 'الخامس', '16-والاخيرة').dec),
        (isSeries: true, slug: 'breaking-bad', ord: 'الخامس', episode: true),
      );
      expect(parseTopcinemaPage('$host/category/افلام-انمي-2/'), isNull);
    });

    test('dune + 2021: the 2021 film is certain, though the search lists it last', () {
      final r = movies(dune, 'dune', '2021');
      expect(r.certain?.slug, 'dune-2021');
      expect(r.certain!.urls.first, film('dune-2021').raw);
      expect(r.list.first, same(r.certain));
    });

    test('dune without a year, next to its sequels: not sure, the exact title first', () {
      final r = movies(dune, 'dune');
      expect(r.certain, isNull);
      expect(titles(r), ['Dune (2021)', 'Dune Part Three (2026)', 'Dune Part Two (2024)']);
    });

    test('dune without a year when it is the only title found: certain', () {
      expect(movies([dune[0], dune[3]], 'dune').certain?.slug, 'dune-2021');
    });

    test('dune without a year and two films called dune: not sure, exact titles first', () {
      final r = movies([...dune, film('dune-1984')], 'dune');
      expect(r.certain, isNull);
      expect(titles(r), ['Dune (2021)', 'Dune (1984)', 'Dune Part Three (2026)', 'Dune Part Two (2024)']);
    });

    test('dune + 1984 when the site only has 2021 and the sequels: not sure', () {
      final r = movies(dune, 'dune', '1984');
      expect(r.certain, isNull);
      expect(titles(r), ['Dune (2021)', 'Dune Part Two (2024)', 'Dune Part Three (2026)']);
    });

    test('only related titles: not sure, closest year first', () {
      final r = movies(dune.sublist(0, 3), 'dune', '2024');
      expect(r.certain, isNull);
      expect(titles(r), ['Dune Part Two (2024)', 'Dune Part Three (2026)']);
    });

    test('a canonical guess that exists is a candidate; with the year in it, it is certain', () {
      final guess = page('فيلم-dune-2021-مترجم');
      final r = movies([guess, ...dune], 'dune', '2021');
      expect(r.certain?.slug, 'dune-2021');
      expect(r.certain!.urls, [guess.raw, film('dune-2021').raw]);
    });

    test('a guess without a year next to the same title with a year: not sure unless the year is wanted', () {
      final pages = [page('فيلم-dune-مترجم'), ...dune];
      expect(movies(pages, 'dune').certain, isNull);
      expect(movies(pages, 'dune', '2021').certain?.slug, 'dune-2021');
    });

    test('the only exact title, no year on either side: certain', () {
      final r = movies([film('heat'), film('heat-wave-2020')], 'heat');
      expect(r.certain?.slug, 'heat');
      expect(r.certain!.title, 'Heat');
    });

    test('the only exact title has no year in its url and a year is wanted: certain', () {
      expect(shows([season('breaking-bad')], 'breaking-bad', '2008').certain?.slug, 'breaking-bad');
      expect(movies([film('heat')], 'heat', '1995').certain?.slug, 'heat');
    });

    test('homepage content for an unmatched search is ignored', () {
      final home = [film('savage-house-2026'), season('house-of-the-dragon'), page('category/افلام-انمي-2')];
      expect(movies(home, 'zzqqxxyy').list, isEmpty);
      expect(movies(home, 'zzqqxxyy').certain, isNull);
      expect(shows(home, 'dune', '2021').list, isEmpty);
    });

    test('whole words only: killhouse is not house; the-last-house is related, not exact', () {
      final r = movies([film('killhouse-2026'), film('the-last-house-2026')], 'house');
      expect(r.certain, isNull);
      expect(titles(r), ['The Last House (2026)']);
    });

    test('an Arabic name in front of the English one is the same title', () {
      final r = shows([episode('فخ-الفئران-mousetrap', 'الاول', 2), episode('فخ-الفئران-mousetrap', 'الاول', 1)], 'mousetrap');
      expect(r.certain?.slug, 'فخ-الفئران-mousetrap');
      expect(r.certain!.title, 'فخ الفئران Mousetrap');
      expect(r.certain!.ords, ['الاول']);
      expect(r.certain!.urls, isEmpty);
    });

    test('a series search lists episodes: one candidate per show, movies left out', () {
      final r = shows([
        film('savage-house-2026'),
        episode('house-of-the-dragon', 'الثالث', 8),
        episode('house-of-the-dragon', 'الاول', 10),
        episode('little-house-on-the-prairie', 'الاول', 1),
      ], 'house');
      expect(r.certain, isNull);
      expect(titles(r), ['House Of The Dragon', 'Little House On The Prairie']);
      expect(r.list.first.ords, ['الثالث', 'الاول']);
    });

    test('a title that ends in a number that looks like a year', () {
      final r = movies([film('blade-runner-2049-2017'), film('blade-runner-1982')], 'blade-runner-2049', '2017');
      expect(r.certain?.slug, 'blade-runner-2049-2017');
      expect(r.certain!.title, 'Blade Runner 2049 (2017)');
      expect(movies([film('1917-2019')], '1917', '2019').certain?.title, '1917 (2019)');
    });

    test('the year typed in the name ("dune 2021")', () {
      expect(movies(dune, 'dune-2021', '2021').certain?.slug, 'dune-2021');
      expect(movies(dune, 'dune-2021').certain?.slug, 'dune-2021');
    });
  });

  group('the phone search (TopcinemaScraper)', () {
    test('dune + 2021 → the 2021 page; the guesses with the year are asked for', () async {
      final asked = <String>[];
      final pages = await site(search: dune, asked: asked).moviePages('Dune', host: host, year: '2021');
      expect(pages, [film('dune-2021').raw]);
      expect(asked, contains('$host/فيلم-dune-2021-مترجم-اون-لاين/'));
    });

    test('a guess that exists and the search hit are one film: both addresses, the guess first', () async {
      final guess = '$host/${Uri.encodeComponent('فيلم-dune-2021-مترجم')}/';
      final pages = await site(search: dune, pages: {guess: 'ok'}).moviePages('dune', host: host, year: '2021');
      expect(pages, [guess, film('dune-2021').raw]);
    });

    test('dune without a year → the films to choose from', () async {
      await expectLater(
        site(search: dune).moviePages('dune', host: host),
        throwsA(isA<TopcinemaChoiceNeeded>().having((e) => e.candidates, 'candidates', [
          TopcinemaCandidate(title: 'Dune (2021)', url: film('dune-2021').raw, isSeries: false),
          TopcinemaCandidate(title: 'Dune Part Three (2026)', url: film('dune-part-three-2026').raw, isSeries: false),
          TopcinemaCandidate(title: 'Dune Part Two (2024)', url: film('dune-part-two-2024').raw, isSeries: false),
        ])),
      );
    });

    test('a name the site does not have: the last guess is still handed over, as before', () async {
      final pages = await site(search: [film('savage-house-2026')]).moviePages('zzqq', host: host);
      expect(pages, ['$host/${Uri.encodeComponent('فيلم-zzqq-مترجم')}/']);
    });

    test('a series the site lists only as episodes of other shows → the shows to choose from', () async {
      final search = [episode('house-of-the-dragon', 'الثالث', 8), episode('house-of-cards', 'السادس', 1)];
      await expectLater(
        site(search: search).seriesByName('house of', host: host),
        throwsA(isA<TopcinemaChoiceNeeded>().having((e) => [for (final c in e.candidates) (c.title, Uri.decodeFull(c.url), c.isSeries)], 'candidates', [
          ('House Of The Dragon', '$host/series/مسلسل-house-of-the-dragon-الموسم-الثالث-مترجم/', true),
          ('House Of Cards', '$host/series/مسلسل-house-of-cards-الموسم-السادس-مترجم/', true),
        ])),
      );
    });

    test('a series found by its Arabic-prefixed name in the search is opened', () async {
      const slug = 'فخ-الفئران-mousetrap';
      final ep = episode(slug, 'الاول', 4);
      final s = await site(search: [ep], pages: {season(slug).raw: html([ep, season(slug)])}).seriesByName('Mousetrap', host: host);
      expect(s.page, season(slug).raw);
      expect(s.episodes.single.number, 4);
    });

    test('nothing with the words → not found', () async {
      await expectLater(
        site(search: [film('savage-house-2026'), episode('house-of-cards', 'الاول', 1)]).seriesByName('dune', host: host),
        throwsA(isA<ServerException>().having((e) => e.message, 'message', 'topcinema_not_found')),
      );
    });
  });

  group('TopcinemaRemoteDataSource: choice needed', () {
    final serverFilms = {
      'results': [
        {'label': 'Dune (2021)', 'ref': film('dune-2021').raw, 'url': null, 'kind': 'mp4', 'extra': {'choice': true}},
        {'label': 'Dune Part Two (2024)', 'ref': film('dune-part-two-2024').raw, 'url': null, 'kind': 'mp4'},
      ],
    };
    final serverShows = {
      'seasons': [],
      'episodes': [],
      'candidates': [
        {'title': 'House Of The Dragon', 'ref': season('house-of-the-dragon').raw},
        {'title': 'House Of Cards', 'ref': season('house-of-cards').raw},
      ],
    };
    TopcinemaScraper never() => TopcinemaScraper(MockClient((r) async => fail('the phone searched: ${r.url}')));

    test('server first, movie: its candidates reach the caller; the phone is not asked; year + choose are sent', () async {
      final api = _Api(find: serverFilms);
      final ds = TopcinemaRemoteDataSourceImpl(never(), api, serverFirst: () => true);
      await expectLater(
        ds.resolveMovie('dune', host: host, year: '2021', choose: true),
        throwsA(isA<TopcinemaChoiceNeeded>().having((e) => e.candidates, 'candidates', [
          TopcinemaCandidate(title: 'Dune (2021)', url: film('dune-2021').raw, isSeries: false),
          TopcinemaCandidate(title: 'Dune Part Two (2024)', url: film('dune-part-two-2024').raw, isSeries: false),
        ])),
      );
      expect(api.posts.single.$2, {'name': 'dune', 'type': 'movie', 'site': host, 'year': '2021', 'choose': true});
    });

    test('server first, series: its candidates reach the caller; the phone is not asked', () async {
      final ds = TopcinemaRemoteDataSourceImpl(never(), _Api(episodes: serverShows), serverFirst: () => true);
      await expectLater(ds.series(name: 'house of', host: host, choose: true), choiceOf(['House Of The Dragon', 'House Of Cards']));
    });

    test('phone first: its candidates reach the caller; the server is not asked', () async {
      final api = _Api(find: serverFilms);
      final ds = TopcinemaRemoteDataSourceImpl(site(search: dune), api, serverFirst: () => false);
      await expectLater(
        ds.resolveMovie('dune', host: host, choose: true),
        choiceOf(['Dune (2021)', 'Dune Part Three (2026)', 'Dune Part Two (2024)']),
      );
      expect(api.posts, isEmpty);
      expect(api.resolved, isEmpty);
    });

    test('the first side failed and the backup is not sure: the candidates, not the error', () async {
      final ds = TopcinemaRemoteDataSourceImpl(site(search: dune), _Api(down: true), serverFirst: () => true);
      await expectLater(
        ds.resolveMovie('dune', host: host, choose: true),
        choiceOf(['Dune (2021)', 'Dune Part Three (2026)', 'Dune Part Two (2024)']),
      );
    });

    test('after the pick: a movie resolves by its page, a series opens by its page', () async {
      final api = _Api(episodes: {
        'seasons': [
          {'number': 1, 'title': 'S1', 'ref': season('house-of-cards').raw},
        ],
        'episodes': [],
      });
      final ds = TopcinemaRemoteDataSourceImpl(never(), api, serverFirst: () => true);
      final movie = TopcinemaCandidate(title: 'Dune (2021)', url: film('dune-2021').raw, isSeries: false);
      expect((await ds.resolveCandidate(movie)).single.url, 'https://cdn.test/1.mp4');
      expect(api.resolved.single, film('dune-2021').dec);

      final show = TopcinemaCandidate(title: 'House Of Cards', url: season('house-of-cards').raw, isSeries: true);
      expect((await ds.seriesOf(show)).seasons.single.number, 1);
      expect(api.posts.single.$2?['seasonRef'], season('house-of-cards').raw);
    });

    test('without choose (a caller with no choice screen): the best candidate is used, nothing is thrown', () async {
      final api = _Api();
      final ds = TopcinemaRemoteDataSourceImpl(site(search: dune), api, serverFirst: () => false);
      final sources = await ds.resolveMovie('dune', host: host);
      expect(sources.single.url, 'https://cdn.test/1.mp4');
      expect(api.resolved.single, film('dune-2021').dec);
      expect(api.posts, isEmpty);
    });

    test('with the year the right film is used without asking', () async {
      final api = _Api();
      final ds = TopcinemaRemoteDataSourceImpl(site(search: dune), api, serverFirst: () => false);
      await ds.resolveMovie('dune', host: host, year: '2021', choose: true);
      expect(api.resolved.single, film('dune-2021').dec);
    });
  });

  test('next episode: a name that could be several shows is "show not found", never another show', () async {
    final api = _Api(episodes: {
      'seasons': [],
      'episodes': [],
      'candidates': [
        {'title': 'House Of The Dragon', 'ref': season('house-of-the-dragon').raw},
      ],
    });
    final ds = _OneHost(TopcinemaRemoteDataSourceImpl(TopcinemaScraper(MockClient((_) async => http.Response('', 404))), api, serverFirst: () => true));
    await expectLater(
      TopcinemaNextEpisode(ds, _Storage()).find(imdbId: 'tt1', showNames: ['House'], season: 1, episode: 1),
      throwsA(isA<ServerException>().having((e) => e.message, 'message', 'topcinema_show_not_found')),
    );
    expect(api.posts.single.$2?['choose'], true);
    expect(api.resolved, isEmpty);
  });

  test('generic sources: the candidates of an episodes answer are read', () async {
    final api = _Api(episodes: {
      'seasons': [],
      'episodes': [],
      'candidates': [
        {'title': 'Show (2019)', 'ref': 'https://x.test/show-2019'},
        {'title': '', 'ref': 'dropped'},
        {'title': 'No ref', 'ref': null},
      ],
    });
    final ds = SourcesRemoteDataSourceImpl(api);
    final r = await ds.episodes('topcinema', {'name': 'show', 'type': 'series', 'choose': true});
    expect([for (final c in r.candidates) (c.title, c.ref)], [('Show (2019)', 'https://x.test/show-2019')]);
    expect(r.seasons, isEmpty);

    final plain = await SourcesRemoteDataSourceImpl(_Api(episodes: {'seasons': [], 'episodes': []})).episodes('x', {});
    expect(plain.candidates, isEmpty);
  });
}

/// The datasource with one fixed mirror (the real list comes from the API).
class _OneHost implements TopcinemaRemoteDataSource {
  _OneHost(this._inner);
  final TopcinemaRemoteDataSource _inner;

  @override
  Future<List<TopcinemaHost>> hosts() async => const [TopcinemaHost(id: 1, url: host)];

  @override
  Future<TopcinemaSeries> series({String? name, String? url, String? host, String? year, bool choose = false}) =>
      _inner.series(name: name, url: url, host: host, year: year, choose: choose);

  @override
  Future<List<TopcinemaSource>> resolveEpisode(String episodeUrl) => _inner.resolveEpisode(episodeUrl);

  @override
  Future<List<TopcinemaSource>> resolveMovie(String title, {String? host, String? year, bool choose = false}) =>
      _inner.resolveMovie(title, host: host, year: year, choose: choose);
}
