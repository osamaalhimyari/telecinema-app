import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/core/errors/exceptions.dart';
import 'package:watch_aprty_app/features/topcinema/data/datasources/topcinema_remote_datasource.dart';
import 'package:watch_aprty_app/features/topcinema/data/topcinema_next_episode.dart';
import 'package:watch_aprty_app/features/topcinema/domain/entities/topcinema_host.dart';
import 'package:watch_aprty_app/features/topcinema/domain/entities/topcinema_series.dart';
import 'package:watch_aprty_app/features/topcinema/domain/entities/topcinema_source.dart';
import 'package:watch_aprty_app/features/watch/domain/entities/episode_number.dart';
import 'package:watch_aprty_app/logic/storage/key_value_storage.dart';

class _Storage implements KeyValueStorage {
  final Map<String, Object> m = {};
  @override
  String? getString(String key) => m[key] as String?;
  @override
  Future<void> setString(String key, String value) async => m[key] = value;
  @override
  bool? getBool(String key) => m[key] as bool?;
  @override
  Future<void> setBool(String key, bool value) async => m[key] = value;
  @override
  List<String>? getStringList(String key) => m[key] as List<String>?;
  @override
  Future<void> setStringList(String key, List<String> value) async => m[key] = value;
  @override
  Future<void> remove(String key) async => m.remove(key);
  @override
  Set<String> keys() => m.keys.toSet();
}

/// A fake site: [seasons] maps a season number to its episode count. The show
/// is found only by [name] on [goodHost]; [downHost] is unreachable.
class _Site implements TopcinemaRemoteDataSource {
  _Site(this.seasons, {this.name = 'the-show', this.downHost});
  final Map<int, int> seasons;
  final String name;
  final String goodHost = 'https://b';
  final String? downHost;
  final List<String> calls = [];

  TopcinemaSeries _page(int season) => TopcinemaSeries(
    page: 's$season',
    seasons: [
      for (final s in seasons.keys) TopcinemaSeason(number: s, title: 'Season $s', url: 's$s'),
    ],
    episodes: [
      for (var e = 1; e <= seasons[season]!; e++) TopcinemaEpisode(number: e, title: 'E$e', url: 's$season/e$e'),
    ],
  );

  @override
  Future<List<TopcinemaHost>> hosts() async => [
    for (final (i, h) in ['https://a', goodHost, ?downHost].indexed) TopcinemaHost(id: i, url: h),
  ];

  @override
  Future<TopcinemaSeries> series({String? name, String? url, String? host, String? year, bool choose = false}) async {
    calls.add(url ?? '$name@$host');
    if (url != null) return _page(int.parse(url.substring(1)));
    if (host == downHost) throw const ServerException('topcinema_unavailable');
    if (name != this.name || host != goodHost) throw const ServerException('topcinema_not_found');
    return _page(seasons.keys.last);
  }

  @override
  Future<List<TopcinemaSource>> resolveEpisode(String episodeUrl) async => [
    TopcinemaSource(quality: 'h', label: '720p', url: 'https://cdn/$episodeUrl.mp4'),
  ];

  @override
  Future<List<TopcinemaSource>> resolveMovie(String title, {String? host, String? year, bool choose = false}) async => const [];
}

void main() {
  group('EpisodeNumber', () {
    test('reads the usual forms', () {
      for (final (name, s, e) in [
        ('Show — S01E02', 1, 2),
        ('Show S1E2', 1, 2),
        ('Show S1-E2', 1, 2),
        ('show s02 e10 1080p', 2, 10),
        ('Show — E05', null, 5),
      ]) {
        final n = EpisodeNumber.parse(name)!;
        expect((n.season, n.episode), (s, e), reason: name);
      }
      expect(EpisodeNumber.parse('Movie night'), isNull);
      expect(EpisodeNumber.parse('Best 1080p'), isNull);
    });

    test('writes the next number in the same style', () {
      expect(EpisodeNumber.parse('Show — S01E09')!.withNumber(season: 1, episode: 10), 'Show — S01E10');
      expect(EpisodeNumber.parse('Show S1-E4')!.withNumber(season: 1, episode: 5), 'Show S1-E5');
      expect(EpisodeNumber.parse('Show S1-E4')!.withNumber(season: 2, episode: 1), 'Show S2-E1');
      expect(EpisodeNumber.parse('Show — E05')!.withNumber(episode: 6), 'Show — E06');
    });

    test('takes the highest number and the show name', () {
      final n = EpisodeNumber.latest(['The Show — S01E01', 'The Show — S02E01', 'The Show — S01E10', 'Intro'])!;
      expect(n.label, 'S02E01');
      expect(n.showName, 'The Show');
    });
  });

  group('TopcinemaNextEpisode', () {
    test('next episode in the same season, found by the name on another mirror', () async {
      final site = _Site({1: 3, 2: 2});
      final storage = _Storage();
      final r = await TopcinemaNextEpisode(site, storage).find(
        imdbId: 'tt1',
        showNames: ['The Show'],
        season: 1,
        episode: 1,
      );
      expect((r.season, r.episode), (1, 2));
      expect(r.sources.single.url, 'https://cdn/s1/e2.mp4');
      expect(storage.getString('topcinema_show_tt1'), contains('https://b'));
    });

    test('end of a season goes to the next season', () async {
      final r = await TopcinemaNextEpisode(_Site({1: 3, 2: 2}), _Storage()).find(
        imdbId: 'tt1',
        showNames: ['The Show'],
        season: 1,
        episode: 3,
      );
      expect((r.season, r.episode), (2, 1));
    });

    test('last episode of the last season: no newer episode', () async {
      expect(
        () => TopcinemaNextEpisode(_Site({1: 3, 2: 2}), _Storage()).find(
          imdbId: 'tt1',
          showNames: ['The Show'],
          season: 2,
          episode: 2,
        ),
        throwsA(isA<ServerException>().having((e) => e.message, 'message', 'topcinema_no_newer_episode')),
      );
    });

    test('the saved name and mirror are used first', () async {
      final site = _Site({1: 5}, name: 'saved-name');
      final next = TopcinemaNextEpisode(site, _Storage())..remember('tt1', name: 'saved-name', host: 'https://b');
      final r = await next.find(imdbId: 'tt1', showNames: ['Other Title'], season: 1, episode: 4);
      expect(r.episode, 5);
      expect(site.calls.first, 'saved-name@https://b');
    });

    test('a saved mirror that is down falls back to the others', () async {
      final site = _Site({1: 5}, downHost: 'https://down');
      final next = TopcinemaNextEpisode(site, _Storage())..remember('tt1', name: 'the-show', host: 'https://down');
      final r = await next.find(imdbId: 'tt1', showNames: const [], season: 1, episode: 1);
      expect(r.episode, 2);
    });

    test('a show not on the site says so', () async {
      expect(
        () => TopcinemaNextEpisode(_Site({1: 3}), _Storage()).find(
          imdbId: 'tt1',
          showNames: ['Unknown'],
          season: 1,
          episode: 1,
        ),
        throwsA(isA<ServerException>().having((e) => e.message, 'message', 'topcinema_show_not_found')),
      );
    });
  });
}
