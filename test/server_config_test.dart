import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/core/config/app_config.dart';
import 'package:watch_aprty_app/core/config/remote_app_config.dart';
import 'package:watch_aprty_app/core/config/server_address.dart';
import 'package:watch_aprty_app/core/config/server_config_service.dart';
import 'package:watch_aprty_app/core/network/dio_api_client.dart';
import 'package:watch_aprty_app/features/push/data/config_refresh.dart';
import 'package:watch_aprty_app/logic/socket/socket_cubit.dart';
import 'package:watch_aprty_app/logic/storage/key_value_storage.dart';
import 'package:watch_aprty_app/logic/storage/shared_prefs_storage.dart';

class _Storage implements KeyValueStorage {
  final Map<String, Object> map = {};

  @override
  String? getString(String key) => map[key] as String?;
  @override
  Future<void> setString(String key, String value) async => map[key] = value;
  @override
  bool? getBool(String key) => map[key] as bool?;
  @override
  Future<void> setBool(String key, bool value) async => map[key] = value;
  @override
  List<String>? getStringList(String key) => map[key] as List<String>?;
  @override
  Future<void> setStringList(String key, List<String> value) async => map[key] = value;
  @override
  Future<void> remove(String key) async => map.remove(key);
  @override
  Set<String> keys() => map.keys.toSet();
}

class _Source implements RemoteConfigSource {
  Map<String, String> values = {};
  bool fail = false;
  int fetches = 0;
  int forced = 0;
  final controller = StreamController<void>.broadcast();

  @override
  Future<Map<String, String>> fetch({required bool force}) async {
    fetches++;
    if (force) forced++;
    if (fail) throw Exception('no network');
    return values;
  }

  /// What the phone already holds when a fetch fails.
  Map<String, String> onPhone = {};

  @override
  Future<Map<String, String>> current() async => onPhone;

  @override
  Future<Map<String, String>> activate() async => values;

  @override
  Stream<void> get updates => controller.stream;
}

const _builtIn = 'https://old.example.net';
const _key = RemoteAppConfig.serverBaseUrlKey;

void main() {
  late _Storage storage;
  late _Source source;
  late Set<String> alive;
  late List<String> probed;
  late DateTime clock;

  final made = <ServerConfigService>[];

  ServerConfigService service({String? debugServer, Duration retry = const Duration(minutes: 1)}) {
    final s = ServerConfigService(
      storage: storage,
      source: source,
      probe: (url) async {
        probed.add(url);
        return alive.contains(url);
      },
      builtIn: _builtIn,
      debugServer: debugServer,
      now: () => clock,
      pendingRetryDelay: retry,
    );
    made.add(s);
    return s;
  }

  setUp(() {
    storage = _Storage();
    source = _Source();
    alive = {_builtIn, 'https://new.example.com', 'https://third.example.org'};
    probed = [];
    clock = DateTime(2026, 1, 1);
    AppConfig.baseUrl = _builtIn;
  });

  tearDown(() async {
    for (final s in made) {
      await s.dispose();
    }
    made.clear();
    AppConfig.baseUrl = AppConfig.defaultBaseUrl;
  });

  group('address check (Remote Config values)', () {
    test('accepts plain https hosts and gives the plain form', () {
      expect(ServerAddress.parseRemote('https://telecinema.runasp.net'), 'https://telecinema.runasp.net');
      expect(ServerAddress.parseRemote('  https://New.Example.com/  '), 'https://new.example.com');
      expect(ServerAddress.parseRemote('https://a-b.example.co.uk:8443'), 'https://a-b.example.co.uk:8443');
      expect(ServerAddress.parseRemote('https://example.com:443'), 'https://example.com');
    });

    test('refuses hostile or broken values', () {
      const bad = [
        '',
        '   ',
        'http://example.com',
        'ftp://example.com',
        'example.com',
        '//example.com',
        'https://',
        'https:///example.com',
        'https://user:pass@example.com',
        'https://good.example.com@evil.com',
        'https://example.com/path',
        'https://example.com/api/../x',
        'https://example.com//',
        'https://example.com?x=1',
        'https://example.com#frag',
        'https://example.com\\@evil.com',
        'https://evil.com%2f.example.com',
        'https://exa mple.com',
        'https://example.com\nhttps://evil.com',
        'https://localhost',
        'https://192.168.1.5',
        'https://1.2.3.4:8080',
        'https://[::1]',
        'https://-bad.example.com',
        'https://bad-.example.com',
        'https://exa_mple.com',
        'https://example..com',
        'https://.example.com',
        'https://example.com.',
        'https://example.com:0',
        'https://example.com:99999',
        'https://example.com:port',
        'https://пример.com',
        'javascript:alert(1)',
        'https://example.com, https://evil.com',
      ];
      for (final value in bad) {
        expect(ServerAddress.parseRemote(value), isNull, reason: value);
      }
      expect(ServerAddress.parseRemote(null), isNull);
      expect(ServerAddress.parseRemote('https://${'a' * 300}.com'), isNull);
    });

    test('a refused value is flagged, a missing one is not', () {
      expect(RemoteAppConfig.fromValues({}).serverBaseUrl, isNull);
      expect(RemoteAppConfig.fromValues({}).serverRejected, isFalse);
      expect(RemoteAppConfig.fromValues({_key: ' '}).serverRejected, isFalse);
      expect(RemoteAppConfig.fromValues({_key: 'http://x.com'}).serverRejected, isTrue);
      expect(RemoteAppConfig.fromValues({_key: 'https://x.com'}).serverBaseUrl, 'https://x.com');
    });
  });

  group('precedence', () {
    test('debug > custom > remote > built-in', () {
      String pick({String? debug, String? manual, String? remote}) =>
          ServerAddress.resolve(debug: debug, manual: manual, remote: remote, builtIn: 'B');
      expect(pick(), 'B');
      expect(pick(remote: 'R'), 'R');
      expect(pick(remote: 'R', manual: 'M'), 'M');
      expect(pick(remote: 'R', manual: 'M', debug: 'D'), 'D');
    });

    test('the debug server exists in debug builds only', () {
      expect(ServerAddress.debugServer(debugMode: true, define: 'http://10.0.2.2:3333/'), 'http://10.0.2.2:3333');
      expect(ServerAddress.debugServer(debugMode: false, define: 'http://10.0.2.2:3333'), isNull);
      expect(ServerAddress.debugServer(debugMode: true, define: ''), isNull);
    });

    test('from saved values', () {
      String pick({String define = ''}) =>
          ServerAddress.fromStorage(storage, debugMode: true, builtIn: _builtIn, define: define);
      expect(pick(), _builtIn);
      storage.map[StorageKeys.remoteServerBaseUrl] = 'https://new.example.com';
      expect(pick(), 'https://new.example.com');
      storage.map[StorageKeys.serverBaseUrl] = 'http://192.168.1.9:3333';
      expect(pick(), 'http://192.168.1.9:3333');
      expect(pick(define: 'http://10.0.2.2:3333'), 'http://10.0.2.2:3333');
    });

    test('a saved remote value that is not acceptable is ignored', () {
      storage.map[StorageKeys.remoteServerBaseUrl] = 'http://evil.example.com';
      expect(ServerAddress.fromStorage(storage, debugMode: false, builtIn: _builtIn), _builtIn);
    });

    test('a Settings value equal to an official address is not an override', () {
      storage.map[StorageKeys.remoteServerBaseUrl] = 'https://new.example.com';
      storage.map[StorageKeys.retiredServerUrls] = ['https://older.example.com'];
      for (final stale in [_builtIn, '$_builtIn/', 'https://new.example.com', 'https://older.example.com']) {
        storage.map[StorageKeys.serverBaseUrl] = stale;
        expect(ServerAddress.manual(storage, builtIn: _builtIn), isNull, reason: stale);
        expect(
          ServerAddress.fromStorage(storage, debugMode: false, builtIn: _builtIn),
          'https://new.example.com',
          reason: stale,
        );
      }
    });

    test('start-up drops a stale Settings value and uses the saved remote one', () async {
      storage.map[StorageKeys.serverBaseUrl] = _builtIn;
      storage.map[StorageKeys.remoteServerBaseUrl] = 'https://new.example.com';
      await service().applySaved();
      expect(AppConfig.baseUrl, 'https://new.example.com');
      expect(storage.map.containsKey(StorageKeys.serverBaseUrl), isFalse);
    });

    test('start-up keeps a custom Settings value', () async {
      storage.map[StorageKeys.serverBaseUrl] = 'http://192.168.1.9:3333';
      storage.map[StorageKeys.remoteServerBaseUrl] = 'https://new.example.com';
      await service().applySaved();
      expect(AppConfig.baseUrl, 'http://192.168.1.9:3333');
      expect(storage.map[StorageKeys.serverBaseUrl], 'http://192.168.1.9:3333');
    });

    test('the debug server wins and nothing is fetched', () async {
      storage.map[StorageKeys.remoteServerBaseUrl] = 'https://new.example.com';
      source.values = {_key: 'https://third.example.org'};
      final s = service(debugServer: 'http://10.0.2.2:3333');
      await s.applySaved();
      expect(await s.refresh(force: true), isFalse);
      expect(await s.recover(), isFalse);
      expect(AppConfig.baseUrl, 'http://10.0.2.2:3333');
      expect(source.fetches, 0);
    });
  });

  group('refresh', () {
    test('a new address is saved, applied and announced', () async {
      final s = service();
      await s.applySaved();
      final switched = <String>[];
      s.onSwitched.add(switched.add);
      source.values = {_key: 'https://new.example.com/'};

      expect(await s.refresh(), isTrue);
      expect(AppConfig.baseUrl, 'https://new.example.com');
      expect(storage.map[StorageKeys.remoteServerBaseUrl], 'https://new.example.com');
      expect(storage.map[StorageKeys.retiredServerUrls], [_builtIn]);
      expect(switched, ['https://new.example.com']);

      // Same value again: nothing happens.
      expect(await s.refresh(), isFalse);
      expect(switched.length, 1);
    });

    test('the value changes again', () async {
      final s = service();
      await s.applySaved();
      source.values = {_key: 'https://new.example.com'};
      await s.refresh();
      source.values = {_key: 'https://third.example.org'};
      expect(await s.refresh(), isTrue);
      expect(AppConfig.baseUrl, 'https://third.example.org');
      expect(storage.map[StorageKeys.retiredServerUrls], containsAll([_builtIn, 'https://new.example.com']));
    });

    test('a failed fetch keeps the saved address', () async {
      storage.map[StorageKeys.remoteServerBaseUrl] = 'https://new.example.com';
      final s = service();
      await s.applySaved();
      source.fail = true;
      expect(await s.refresh(), isFalse);
      expect(AppConfig.baseUrl, 'https://new.example.com');
      expect(storage.map[StorageKeys.remoteServerBaseUrl], 'https://new.example.com');
    });

    test('a refused value keeps the old address and is never probed', () async {
      final s = service();
      await s.applySaved();
      for (final hostile in ['http://new.example.com', 'https://new.example.com@evil.com', 'https://1.2.3.4']) {
        source.values = {_key: hostile};
        expect(await s.refresh(), isFalse, reason: hostile);
      }
      expect(AppConfig.baseUrl, _builtIn);
      expect(storage.map.containsKey(StorageKeys.remoteServerBaseUrl), isFalse);
      expect(probed, isEmpty);
    });

    test('an address that does not answer is not used', () async {
      final s = service();
      await s.applySaved();
      source.values = {_key: 'https://typo.example.com'};
      expect(await s.refresh(), isFalse);
      expect(AppConfig.baseUrl, _builtIn);
      expect(probed, ['https://typo.example.com']);
      expect(storage.map.containsKey(StorageKeys.remoteServerBaseUrl), isFalse);
    });

    test('a removed parameter goes back to the built-in address', () async {
      storage.map[StorageKeys.remoteServerBaseUrl] = 'https://new.example.com';
      final s = service();
      await s.applySaved();
      source.values = {};
      expect(await s.refresh(), isTrue);
      expect(AppConfig.baseUrl, _builtIn);
      expect(storage.map.containsKey(StorageKeys.remoteServerBaseUrl), isFalse);
    });

    test('a value published while the app is open is applied', () async {
      final s = service();
      await s.applySaved();
      s.start();
      await pumpEventQueue();
      expect(AppConfig.baseUrl, _builtIn);
      source.values = {_key: 'https://new.example.com'};
      source.controller.add(null);
      await pumpEventQueue();
      expect(AppConfig.baseUrl, 'https://new.example.com');
      await s.dispose();
    });

    test('a custom Settings server stays; the official one is still tracked', () async {
      storage.map[StorageKeys.serverBaseUrl] = 'http://192.168.1.9:3333';
      final s = service();
      await s.applySaved();
      source.values = {_key: 'https://new.example.com'};
      expect(await s.refresh(), isFalse);
      expect(AppConfig.baseUrl, 'http://192.168.1.9:3333');
      expect(s.official, 'https://new.example.com');
      await s.useOfficial();
      expect(AppConfig.baseUrl, 'https://new.example.com');
    });
  });

  group('recover (server unreachable)', () {
    test('fetches fresh values and switches', () async {
      final s = service();
      await s.applySaved();
      alive.remove(_builtIn);
      source.values = {_key: 'https://new.example.com'};
      expect(await s.recover(), isTrue);
      expect(source.forced, 1);
      expect(AppConfig.baseUrl, 'https://new.example.com');
    });

    test('is limited: not again within 15 minutes of a good fetch', () async {
      final s = service();
      await s.applySaved();
      expect(await s.recover(), isFalse);
      expect(await s.recover(), isFalse);
      clock = clock.add(const Duration(minutes: 14));
      await s.recover();
      expect(source.forced, 1);
      clock = clock.add(const Duration(minutes: 2));
      await s.recover();
      expect(source.forced, 2);
    });

    test('a failed fetch is tried again after 30 seconds', () async {
      final s = service();
      await s.applySaved();
      source.fail = true;
      await s.recover();
      await s.recover();
      expect(source.forced, 1);
      clock = clock.add(const Duration(seconds: 31));
      source.fail = false;
      source.values = {_key: 'https://new.example.com'};
      expect(await s.recover(), isTrue);
      expect(AppConfig.baseUrl, 'https://new.example.com');
    });

    test('a new address that is not up yet is asked again, without a new fetch', () async {
      final s = service();
      await s.applySaved();
      alive.remove('https://new.example.com');
      source.values = {_key: 'https://new.example.com'};
      expect(await s.recover(), isFalse);
      // Too soon: neither a fetch nor a second question.
      expect(await s.recover(), isFalse);
      expect(probed.length, 1);
      clock = clock.add(const Duration(seconds: 31));
      expect(await s.recover(), isFalse);
      expect(probed.length, 2);
      alive.add('https://new.example.com');
      clock = clock.add(const Duration(seconds: 31));
      expect(await s.recover(), isTrue);
      expect(AppConfig.baseUrl, 'https://new.example.com');
      expect(source.forced, 1);
    });

    test('a new address that is not up yet is asked again by itself', () async {
      final s = service(retry: const Duration(milliseconds: 20));
      await s.applySaved();
      alive.remove('https://new.example.com');
      source.values = {_key: 'https://new.example.com'};
      expect(await s.refresh(), isFalse);
      alive.add('https://new.example.com');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(AppConfig.baseUrl, 'https://new.example.com');
      expect(source.fetches, 1);
    });

    test('a fetch that fails still uses a newer value already on the phone', () async {
      final s = service();
      await s.applySaved();
      source.fail = true;
      source.onPhone = {_key: 'https://new.example.com'};
      expect(await s.recover(), isTrue);
      expect(AppConfig.baseUrl, 'https://new.example.com');
    });

    test('a fetch that fails never means "parameter removed"', () async {
      storage.map[StorageKeys.remoteServerBaseUrl] = 'https://new.example.com';
      final s = service();
      await s.applySaved();
      source.fail = true;
      source.onPhone = {};
      expect(await s.recover(), isFalse);
      expect(AppConfig.baseUrl, 'https://new.example.com');
    });

    test('a forced refresh during an ordinary one fetches again', () async {
      final s = service();
      await s.applySaved();
      final ordinary = s.refresh();
      final forced = s.refresh(force: true);
      await Future.wait([ordinary, forced]);
      expect(source.fetches, 2);
      expect(source.forced, 1);
    });

    test('calls at the same time share one fetch', () async {
      final s = service();
      await s.applySaved();
      source.values = {_key: 'https://new.example.com'};
      final results = await Future.wait([s.recover(), s.recover(), s.recover()]);
      expect(results, [true, true, true]);
      expect(source.forced, 1);
    });

    test('a dead custom server is reported once, not replaced', () async {
      storage.map[StorageKeys.serverBaseUrl] = 'https://mine.example.com';
      final s = service();
      await s.applySaved();
      var told = 0;
      s.onCustomServerDown = () => told++;
      expect(await s.recover(), isFalse);
      await pumpEventQueue();
      expect(told, 1);
      expect(AppConfig.baseUrl, 'https://mine.example.com');
      clock = clock.add(const Duration(hours: 1));
      await s.recover();
      await pumpEventQueue();
      expect(told, 1);
    });

    test('a custom server that answers is not reported', () async {
      storage.map[StorageKeys.serverBaseUrl] = 'https://mine.example.com';
      alive.add('https://mine.example.com');
      final s = service();
      await s.applySaved();
      var told = 0;
      s.onCustomServerDown = () => told++;
      await s.recover();
      await pumpEventQueue();
      expect(told, 0);
    });
  });

  group('server answer check', () {
    test('only the version check answer passes', () {
      expect(isVersionAnswer(200, '{"success":true,"data":{"updateAvailable":false}}'), isTrue);
      expect(isVersionAnswer(200, '<html>parked domain</html>'), isFalse);
      expect(isVersionAnswer(200, '{"success":true}'), isFalse);
      expect(isVersionAnswer(200, '{"success":false,"data":{"updateAvailable":false}}'), isFalse);
      expect(isVersionAnswer(404, '{"success":true,"data":{"updateAvailable":false}}'), isFalse);
      expect(isVersionAnswer(302, ''), isFalse);
    });
  });

  group('push', () {
    test('only the refresh type matters; an address in the push is ignored', () {
      expect(ConfigRefreshPush.matches({'type': 'config_refresh'}), isTrue);
      expect(ConfigRefreshPush.matches({'type': 'config_refresh', 'server_base_url': 'https://evil.com'}), isTrue);
      expect(ConfigRefreshPush.matches({'type': 'invite'}), isFalse);
      expect(ConfigRefreshPush.matches({'server_base_url': 'https://evil.com'}), isFalse);
    });
  });

  group('API client', () {
    DioException error(DioExceptionType type, {int? code, Object? data}) {
      final options = RequestOptions(path: '/x');
      return DioException(
        requestOptions: options,
        type: type,
        response: code == null ? null : Response(requestOptions: options, statusCode: code, data: data),
      );
    }

    test('what counts as "server unreachable"', () {
      expect(DioApiClient.isServerUnreachable(error(DioExceptionType.connectionError)), isTrue);
      expect(DioApiClient.isServerUnreachable(error(DioExceptionType.connectionTimeout)), isTrue);
      expect(DioApiClient.isServerUnreachable(error(DioExceptionType.badResponse, code: 404, data: '<html>')), isTrue);
      expect(DioApiClient.isServerUnreachable(error(DioExceptionType.badResponse, code: 503, data: '')), isTrue);
      expect(
        DioApiClient.isServerUnreachable(error(DioExceptionType.badResponse, code: 404, data: {'message': 'room_not_found'})),
        isFalse,
      );
      expect(DioApiClient.isServerUnreachable(error(DioExceptionType.badResponse, code: 401, data: '')), isFalse);
      expect(DioApiClient.isServerUnreachable(error(DioExceptionType.cancel)), isFalse);
    });

    test('a failed request is sent again on the new address', () async {
      final hosts = <String>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://ignored.example.com/api'));
      final client = DioApiClient(dio: dio);
      // Last interceptor: answers instead of the network.
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) {
            hosts.add(o.uri.host);
            if (o.uri.host == 'old.example.net') {
              return h.reject(DioException(requestOptions: o, type: DioExceptionType.connectionError), true);
            }
            h.resolve(Response(requestOptions: o, statusCode: 200, data: <String, dynamic>{'success': true}));
          },
        ),
      );
      var recovers = 0;
      DioApiClient.recoverServer = () async {
        recovers++;
        AppConfig.baseUrl = 'https://new.example.com';
        return true;
      };
      addTearDown(() => DioApiClient.recoverServer = null);

      final res = await client.get('/rooms');
      expect(res.success, isTrue);
      expect(hosts, ['old.example.net', 'new.example.com']);
      expect(recovers, 1);

      // Later requests go straight to the new address.
      await client.get('/rooms');
      expect(hosts.last, 'new.example.com');
      expect(recovers, 1);
    });

    test('no new address: the error is returned, without a second try', () async {
      var sent = 0;
      final dio = Dio();
      final client = DioApiClient(dio: dio);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) {
            sent++;
            h.reject(DioException(requestOptions: o, type: DioExceptionType.connectionError), true);
          },
        ),
      );
      DioApiClient.recoverServer = () async => false;
      addTearDown(() => DioApiClient.recoverServer = null);
      await expectLater(client.get('/rooms'), throwsA(anything));
      expect(sent, 1);
    });
  });

  test('the socket is opened again when the address changes', () async {
    final socket = SocketCubit();
    socket.connect(url: 'https://old.example.net');
    final first = socket.rawSocket;
    socket.connect(url: 'https://old.example.net');
    expect(identical(socket.rawSocket, first), isTrue);
    socket.connect(url: 'https://new.example.com');
    expect(identical(socket.rawSocket, first), isFalse);
    await socket.close();
  });
}
