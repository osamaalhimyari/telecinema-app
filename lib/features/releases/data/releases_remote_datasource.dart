import '/core/errors/exceptions.dart';
import '/core/network/api_client.dart';
import 'release_alert.dart';

/// `/api/releases`: my release alerts and the titles I turned off.
class ReleasesRemoteDataSource {
  ReleasesRemoteDataSource(this._api);

  final ApiClient _api;

  Future<({List<ReleaseAlert> alerts, Set<String> muted})> load() async {
    final res = await _api.get('/releases');
    if (!res.success) throw ServerException(res.message ?? 'error_unknown');
    final d = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : <String, dynamic>{};
    final alerts = d['alerts'] is List
        ? (d['alerts'] as List).whereType<Map>().map((m) => ReleaseAlert.fromJson(Map<String, dynamic>.from(m))).toList()
        : <ReleaseAlert>[];
    final muted = d['muted'] is List ? (d['muted'] as List).map((e) => e.toString()).toSet() : <String>{};
    return (alerts: alerts, muted: muted);
  }

  /// Turns a title's alerts off (`muted: true`) or back on. Kept on the server.
  Future<void> setMuted(String mediaId, bool muted) async {
    final res = await _api.post('/releases/mute', data: {'mediaId': mediaId, 'muted': muted});
    if (!res.success) throw ServerException(res.message ?? 'error_unknown');
  }
}
