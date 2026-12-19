// The app's device approval middleware (Dio interceptor).

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/core/device/device_approval.dart';
import 'package:watch_aprty_app/core/network/device_gate_interceptor.dart';

/// Stands in for the server: records what was sent and answers [status].
class _Server implements HttpClientAdapter {
  int status = 200;
  String message = 'ok';
  final List<RequestOptions> sent = [];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    sent.add(o);
    return ResponseBody.fromString(
      jsonEncode({'success': status == 200, 'message': message, 'data': {'code': 'AB12CD'}}),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Server server;
  late Dio dio;

  setUp(() {
    DeviceApproval.gate.value = null;
    DeviceApproval.hardwareKey = 'a-0123456789abcdef';
    DeviceApproval.deviceName = 'Test Phone';
    server = _Server();
    dio = Dio(BaseOptions(baseUrl: 'http://server.test/api'))
      ..httpClientAdapter = server
      ..interceptors.add(DeviceGateInterceptor());
  });

  test('every request carries the phone id and name', () async {
    await dio.get('/rooms');
    expect(server.sent.single.headers['X-Device-Key'], 'a-0123456789abcdef');
    expect(server.sent.single.headers['X-Device-Name'], 'Test Phone');
    expect(DeviceApproval.gate.value, isNull);
  });

  test('403 device_blocked raises the blocked screen with the code', () async {
    server
      ..status = 403
      ..message = 'device_blocked';
    await expectLater(dio.get('/rooms'), throwsA(isA<DioException>()));
    expect(DeviceApproval.gate.value!.blocked, isTrue);
    expect(DeviceApproval.gate.value!.code, 'AB12CD');
  });

  test('another 403 (account_blocked) does not raise it', () async {
    server
      ..status = 403
      ..message = 'account_blocked';
    await expectLater(dio.get('/rooms'), throwsA(isA<DioException>()));
    expect(DeviceApproval.gate.value, isNull);
  });

  test('while blocked: requests are stopped in the app, the check and the updater still go', () async {
    DeviceApproval.report('device_blocked', 'AB12CD');
    await expectLater(
      dio.get('/rooms'),
      throwsA(isA<DioException>().having((e) => e.error, 'error', 'device_blocked')),
    );
    expect(server.sent, isEmpty);
    await dio.get('/device');
    await dio.get('/app/version');
    expect(server.sent.map((o) => o.path), ['/device', '/app/version']);
  });

  test('let in again: requests go out', () async {
    DeviceApproval.report('device_pending', 'AB12CD');
    DeviceApproval.clear();
    await dio.get('/rooms');
    expect(server.sent, hasLength(1));
  });
}
