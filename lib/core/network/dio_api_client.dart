import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '/core/auth/auth_session.dart';
import '/core/config/app_config.dart';
import '/core/device/device_identity.dart';
import '../errors/exceptions.dart';
import 'api_client.dart';
import 'api_response.dart';
import 'device_gate_interceptor.dart';

/// Dio-backed [ApiClient]. Stamps every request with the device id and the
/// signed-in user's Bearer token ([AuthSession]); a `401` / `403
/// account_blocked` answer is reported back to the auth layer.
class DioApiClient implements ApiClient {
  final Dio _dio;

  /// Set at start-up: asks Firebase Remote Config for a new server address
  /// after a request could not reach the server. Null in tests.
  static Future<bool> Function()? recoverServer;

  static const _retriedKey = 'tc_server_retried';

  DioApiClient({Dio? dio}) : _dio = dio ?? _buildDio() {
    _dio.interceptors.add(_serverInterceptor());
    _dio.interceptors.add(_deviceIdInterceptor());
    // Device approval: ids on every request; stops them while blocked.
    _dio.interceptors.add(DeviceGateInterceptor());
    _dio.interceptors.add(_authInterceptor());
    if (kDebugMode) _dio.interceptors.add(_loggingInterceptor());
  }

  /// Sends every request to the current server address (it can change while
  /// the app is open). A request that could not reach the server triggers a
  /// check for a new address, and is sent once more when the address changed.
  Interceptor _serverInterceptor() => InterceptorsWrapper(
    onRequest: (o, h) {
      o.baseUrl = AppConfig.baseApiUrl;
      h.next(o);
    },
    onError: (e, h) async {
      final o = e.requestOptions;
      final recover = recoverServer;
      if (recover == null || !isServerUnreachable(e) || o.extra[_retriedKey] == true) {
        return h.next(e);
      }
      await recover();
      // A sent form (upload) cannot be sent again.
      if (o.baseUrl == AppConfig.baseApiUrl || o.data is FormData) return h.next(e);
      try {
        o.extra[_retriedKey] = true;
        h.resolve(await _dio.fetch(o));
      } on DioException catch (again) {
        h.next(again);
      }
    },
  );

  /// No answer from the server, or an answer that is not from this backend
  /// (the API always answers JSON; a dead domain answers a web page).
  static bool isServerUnreachable(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
        return true;
      case DioExceptionType.badResponse:
        final code = e.response?.statusCode ?? 0;
        return (code == 404 || code >= 500) && e.response?.data is! Map;
      default:
        return false;
    }
  }

  /// Stamps every request with the stable per-install device id, so the server
  /// can tie long-running operations (downloads/torrents) to this device and
  /// the app can list/cancel them across socket reconnects.
  Interceptor _deviceIdInterceptor() => InterceptorsWrapper(
    onRequest: (o, h) {
      final id = DeviceIdHolder.current;
      if (id != null) o.headers['X-Device-Id'] = id;
      h.next(o);
    },
  );

  /// Adds `Authorization: Bearer <token>` and reports auth failures. The
  /// sign-in route itself (`/auth/*`) never triggers the re-auth hook, so a
  /// rejected Google token can't loop.
  Interceptor _authInterceptor() => InterceptorsWrapper(
    onRequest: (o, h) {
      o.headers.addAll(AuthSession.headers);
      h.next(o);
    },
    onError: (e, h) {
      final code = e.response?.statusCode;
      final isAuthRoute = e.requestOptions.path.startsWith('/auth/');
      if (code == 401 && !isAuthRoute) {
        AuthSession.onUnauthorized?.call();
      } else if (code == 403 && _serverMessage(e) == 'account_blocked') {
        AuthSession.onBlocked?.call();
      }
      h.next(e);
    },
  );

  static String? _serverMessage(DioException e) {
    final body = e.response?.data;
    return body is Map ? body['message']?.toString() : null;
  }

  /// Server error keys passed straight through as the exception message, so
  /// the UI can show a specific translated text instead of a generic one.
  static const _passThroughKeys = {
    'unauthenticated',
    'account_blocked',
    'group_not_found',
    'group_not_empty',
    'invalid_invite',
    'room_not_found',
    'not_group_owner',
    'share_link_invalid',
    'legacy_group_cannot_be_public',
    // v2: stream / empty rooms and link sources
    'stream_bad_link',
    'stream_not_video',
    'stream_bad_ref',
    'stream_disabled',
    'room_has_video',
    'source_not_found',
    'source_unavailable',
    'source_timeout',
    'source_not_available',
    'source_blocked_host',
    // Room privileges: the creator hasn't allowed this member to do it.
    'no_permission',
  };

  static Dio _buildDio() => Dio(
    BaseOptions(
      baseUrl: AppConfig.baseApiUrl,
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 30),
      headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
    ),
  );

  Interceptor _loggingInterceptor() => InterceptorsWrapper(
    onRequest: (o, h) {
      debugPrint('🚀 ${o.method} ${o.uri}');
      if (o.data != null && o.data is! FormData) debugPrint('📤 ${o.data}');
      h.next(o);
    },
    onResponse: (r, h) {
      debugPrint('✅ ${r.statusCode} ${r.requestOptions.uri}');
      h.next(r);
    },
    onError: (e, h) {
      debugPrint('❌ ${e.type} ${e.requestOptions.uri} | ${e.message}');
      h.next(e);
    },
  );

  // ---- Public API --------------------------------------------------------

  @override
  Future<ApiResponse> get(String path, {Map<String, dynamic>? queryParameters}) =>
      _send(() => _dio.get(path, queryParameters: queryParameters));

  @override
  Future<ApiResponse> post(
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? queryParameters,
  }) => _send(() => _dio.post(path, data: data, queryParameters: queryParameters));

  @override
  Future<ApiResponse> put(
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? queryParameters,
  }) => _send(() => _dio.put(path, data: data, queryParameters: queryParameters));

  @override
  Future<ApiResponse> patch(
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? queryParameters,
  }) => _send(() => _dio.patch(path, data: data, queryParameters: queryParameters));

  @override
  Future<ApiResponse> delete(
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? queryParameters,
  }) => _send(() => _dio.delete(path, data: data, queryParameters: queryParameters));

  @override
  Future<ApiResponse> postMultipart(
    String path, {
    required FormData data,
    Map<String, dynamic>? queryParameters,
    void Function(int sent, int total)? onSendProgress,
    CancelToken? cancelToken,
  }) => _send(
    () => _dio.post(
      path,
      data: data,
      queryParameters: queryParameters,
      onSendProgress: onSendProgress,
      cancelToken: cancelToken,
    ),
  );

  // ---- Core --------------------------------------------------------------

  Future<ApiResponse> _send(Future<Response<dynamic>> Function() call) async {
    try {
      final r = await call();
      final body = (r.data is Map<String, dynamic>)
          ? r.data as Map<String, dynamic>
          : <String, dynamic>{};

      return ApiResponse(
        success: body['success'] == true,
        message: body['message']?.toString(),
        data: body['data'] ?? body,
        statusCode: r.statusCode ?? 0,
      );
    } on DioException catch (e) {
      throw _mapDioError(e);
    } catch (e) {
      throw ServerException('error_unknown', cause: e);
    }
  }

  ServerException _mapDioError(DioException e) {
    switch (e.type) {
      case DioExceptionType.cancel:
        return const ServerException('operation_canceled');
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const ServerException('error_timeout');
      case DioExceptionType.connectionError:
        return const ServerException('error_no_internet');
      case DioExceptionType.badResponse:
        final code = e.response?.statusCode ?? 0;
        final body = e.response?.data;
        final serverMsg = (body is Map<String, dynamic>) ? body['message']?.toString() : null;
        if (serverMsg != null && _passThroughKeys.contains(serverMsg)) {
          return ServerException(serverMsg, statusCode: code, serverMessage: serverMsg);
        }
        if (code == 401) {
          return ServerException('unauthenticated', statusCode: code, serverMessage: serverMsg);
        }
        if (code == 404) {
          return ServerException('error_not_found', statusCode: code, serverMessage: serverMsg);
        }
        if (code >= 500) {
          return ServerException('error_server', statusCode: code, serverMessage: serverMsg);
        }
        return ServerException(
          'error_request_failed',
          statusCode: code,
          serverMessage: serverMsg,
        );
      default:
        return const ServerException('error_unknown');
    }
  }
}
