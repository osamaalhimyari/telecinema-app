import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:watch_aprty_app/core/errors/exceptions.dart';
import 'package:watch_aprty_app/core/network/api_client.dart';
import 'package:watch_aprty_app/core/network/api_response.dart';
import 'package:watch_aprty_app/features/topcinema/data/datasources/topcinema_remote_datasource.dart';
import 'package:watch_aprty_app/features/topcinema/data/topcinema_scraper.dart';

class _FakeApi implements ApiClient {
  _FakeApi({this.serverBlocked = false});
  final bool serverBlocked;
  final calls = <String>[];

  @override
  Future<ApiResponse> get(String path, {Map<String, dynamic>? queryParameters}) async {
    calls.add(path);
    return const ApiResponse(success: true, data: {
      'sources': [
        {'quality': 'x', 'label': '1080p', 'url': 'https://cdn.test/phone.mp4'},
      ],
    });
  }

  @override
  Future<ApiResponse> post(String path, {Map<String, dynamic>? data, Map<String, dynamic>? queryParameters}) async {
    calls.add(path);
    if (serverBlocked) throw const ServerException('error_server', statusCode: 502);
    if (path.endsWith('/episodes')) {
      return const ApiResponse(success: true, data: {
        'seasons': [
          {'number': 1, 'title': 'S1', 'ref': 'https://m.test/s1'},
        ],
        'episodes': [
          {'number': 2, 'title': 'E2', 'ref': 'https://m.test/e2'},
        ],
      });
    }
    return const ApiResponse(success: true, data: {
      'results': [
        {'label': '720p', 'url': 'https://cdn.test/server.mp4', 'extra': {'quality': 'h', 'sizeMb': 700}},
      ],
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const host = 'https://web1.newmirror.test';
  final episode = '$host/${Uri.encodeComponent('مسلسل-show-الموسم-الاول-الحلقة-3-مترجمة')}/';
  TopcinemaScraper working() =>
      TopcinemaScraper(MockClient((_) async => http.Response('<a href="$episode">x</a>', 200)));
  TopcinemaScraper unreachable() => TopcinemaScraper(MockClient((_) async => throw http.ClientException('blocked')));
  TopcinemaScraper refused() => TopcinemaScraper(MockClient((_) async => http.Response('blocked', 403)));

  test('the phone searches first, also on a mirror with a new domain', () async {
    final api = _FakeApi();
    final s = await TopcinemaRemoteDataSourceImpl(working(), api, serverFirst: () => false).series(name: 'show', host: host);
    expect(s.episodes.single.number, 3);
    expect(api.calls, isEmpty);
  });

  for (final (label, make) in [('unreachable', unreachable), ('refused (403)', refused)]) {
    test('site $label from the phone: the server finds the series', () async {
      final s = await TopcinemaRemoteDataSourceImpl(make(), _FakeApi(), serverFirst: () => false).series(name: 'show', host: host);
      expect(s.seasons.single.url, 'https://m.test/s1');
      expect(s.episodes.single.url, 'https://m.test/e2');
    });
  }

  test('site unreachable from the phone: the server finds the movie', () async {
    final r = await TopcinemaRemoteDataSourceImpl(unreachable(), _FakeApi(), serverFirst: () => false).resolveMovie('film', host: host);
    expect(r.single.url, 'https://cdn.test/server.mp4');
    expect(r.single.quality, 'h');
  });

  // Outside Saudi Arabia the mirror redirects to another domain, and the links
  // on the page are on that domain.
  for (final (label, landing, hops) in [
    ('topcineema.com', 'https://topcineema.com', 1),
    ('a domain never seen before, after 13 hops', 'https://brandnew.test', 13),
  ]) {
    test('redirected to $label: the phone still finds the episodes', () async {
      final path = '${Uri.encodeComponent('مسلسل-show-الموسم-الاول-الحلقة-7-مترجمة')}/';
      final client = MockClient((r) async {
        final at = r.url.host == 'web6.topcinema.fan' ? 0 : int.tryParse(r.url.host.split('.').first.substring(1));
        if (at == null || r.url.host == Uri.parse(landing).host) {
          return http.Response('<a href="$landing/$path">x</a>', 200);
        }
        final next = at + 1 >= hops ? landing : 'https://h${at + 1}.hop.test';
        return http.Response('', 301, headers: {'location': '$next${r.url.path}'});
      });
      final api = _FakeApi();
      final s = await TopcinemaRemoteDataSourceImpl(TopcinemaScraper(client), api, serverFirst: () => false)
          .series(name: 'show', host: 'https://web6.topcinema.fan');
      expect(s.episodes.single.number, 7);
      expect(api.calls, isEmpty);
    });
  }

  test('Settings: server first, the phone as its backup', () async {
    final ok = await TopcinemaRemoteDataSourceImpl(working(), _FakeApi(), serverFirst: () => true)
        .series(name: 'show', host: host);
    expect(ok.episodes.single.number, 2);
    final backup = await TopcinemaRemoteDataSourceImpl(working(), _FakeApi(serverBlocked: true), serverFirst: () => true)
        .series(name: 'show', host: host);
    expect(backup.episodes.single.number, 3);
  });

  test('both blocked: the phone error is shown', () async {
    final ds = TopcinemaRemoteDataSourceImpl(unreachable(), _FakeApi(serverBlocked: true), serverFirst: () => false);
    await expectLater(
      ds.series(name: 'show', host: host),
      throwsA(isA<ServerException>().having((e) => e.message, 'message', 'topcinema_unavailable')),
    );
  });
}
