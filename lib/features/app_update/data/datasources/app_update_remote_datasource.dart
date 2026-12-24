import 'dart:async';
import '/features/event_theme/event_theme_service.dart';
import '/features/ai/data/mlkit_on_device_ai.dart';
import '/injections/injection.dart';
import '/logic/storage/key_value_storage.dart';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import '/core/errors/exceptions.dart';
import '/core/network/api_client.dart';
import '../../domain/entities/app_update_info.dart';
import '../models/app_update_info_model.dart';

abstract class AppUpdateRemoteDataSource {
  Future<AppUpdateInfo> check(int currentVersionCode, String versionName);

  Future<String> downloadApk(
    String url,
    int versionCode, {
    required void Function(int received, int total) onProgress,
    CancelToken? cancelToken,
  });
}

class AppUpdateRemoteDataSourceImpl implements AppUpdateRemoteDataSource {
  AppUpdateRemoteDataSourceImpl(this._client);

  final ApiClient _client;

  /// A bare Dio for the binary APK download — separate from the JSON [ApiClient]
  /// (different content type, progress stream, and an absolute URL).
  final Dio _downloadDio = Dio();

  static const _abiChannel = MethodChannel('telecinema/abi');

  /// The phone's CPU types, best first (e.g. arm64-v8a, armeabi-v7a), or null
  /// off Android.
  Future<List<String>?> _abis() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      return (await _abiChannel.invokeListMethod<String>('abis'))?.toList();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<AppUpdateInfo> check(int currentVersionCode, String versionName) async {
    final res = await _client.get(
      '/app/version',
      queryParameters: {
        'versionCode': currentVersionCode,
        'versionName': versionName,
        'platform': 'android',
        // The server answers with the APK built for this phone's CPU when it
        // has one (smaller than the APK for every phone).
        if (await _abis() case final abis? when abis.isNotEmpty) 'abis': abis.join(','),
      },
    );
    if (!res.success) {
      throw ServerException(res.message ?? 'error_unknown', statusCode: res.statusCode);
    }
    final data = res.data is Map<String, dynamic>
        ? res.data as Map<String, dynamic>
        : <String, dynamic>{};
    // The same answer carries the admin's switch for Moby on the phone.
    await MlKitOnDeviceAi.saveSwitch(sl<KeyValueStorage>(), data['features']);
    // And the name of the active event theme (fetched only when it changes).
    unawaited(sl<EventThemeService>().onLaunchCheck(data['features']));
    return AppUpdateInfoModel.fromJson(data);
  }

  @override
  Future<String> downloadApk(
    String url,
    int versionCode, {
    required void Function(int received, int total) onProgress,
    CancelToken? cancelToken,
  }) async {
    // App-specific external dir needs no storage permission and is readable by
    // the package installer (via open_filex's bundled FileProvider).
    final dir = await getExternalStorageDirectory() ?? await getApplicationSupportDirectory();
    final path = '${dir.path}/update-$versionCode.apk';

    try {
      await _downloadDio.download(
        url,
        path,
        onReceiveProgress: onProgress,
        cancelToken: cancelToken,
        deleteOnError: true,
      );
      return path;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) throw const ServerException('operation_canceled');
      throw ServerException('download_failed', cause: e);
    }
  }
}
