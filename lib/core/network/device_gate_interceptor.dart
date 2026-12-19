import 'package:dio/dio.dart';

import '/core/device/device_approval.dart';

/// The app's middleware for device approval (Admin → Devices on the site).
///
/// Every request carries the phone's own id and name. When the server answers
/// 403 `device_pending` / `device_blocked`, the waiting / blocked screen comes
/// up ([DeviceApproval.gate]). While that screen is up, requests are stopped
/// here instead of being sent, except the ones the screen and the updater
/// need.
class DeviceGateInterceptor extends Interceptor {
  /// Still sent while the device is kept out: the state check behind "Check
  /// again", and the app updater (the server never checks it).
  static bool _alwaysSent(String path) => path == '/device' || path.startsWith('/app/');

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final gate = DeviceApproval.gate.value;
    if (gate != null && !_alwaysSent(options.path)) {
      return handler.reject(
        DioException(
          requestOptions: options,
          type: DioExceptionType.cancel,
          error: gate.blocked ? 'device_blocked' : 'device_pending',
        ),
      );
    }
    options.headers.addAll(DeviceApproval.headers);
    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (err.response?.statusCode == 403) {
      final body = err.response?.data;
      if (body is Map) {
        final data = body['data'];
        DeviceApproval.report(body['message']?.toString(), data is Map ? data['code'] : null);
      }
    }
    handler.next(err);
  }
}
