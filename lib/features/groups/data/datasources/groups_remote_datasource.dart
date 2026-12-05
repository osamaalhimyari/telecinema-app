import '/core/errors/exceptions.dart';
import '/core/network/api_client.dart';
import '../../domain/entities/group.dart';
import '../models/group_model.dart';

/// `/api/groups*` over the app's [ApiClient]. Throws [ServerException] with a
/// stable key (`group_not_found`, `group_not_empty`, `invalid_invite`, …).
abstract class GroupsRemoteDataSource {
  Future<List<Group>> list();
  Future<Group> create(String name);
  Future<Group> get(int id);
  Future<void> rename(int id, String name);
  Future<void> delete(int id);
  Future<GroupInvite> createInvite(int id);
  Future<void> disableInvite(int id);

  /// Joins by invite code; returns the joined group's id.
  Future<int> join(String code);
  Future<void> removeMember(int groupId, int userId);
}

class GroupsRemoteDataSourceImpl implements GroupsRemoteDataSource {
  GroupsRemoteDataSourceImpl(this._client);

  final ApiClient _client;

  @override
  Future<List<Group>> list() async {
    final res = await _client.get('/groups');
    _check(res.success, res.message);
    final data = res.data;
    final raw = data is Map ? data['groups'] : data;
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((m) => GroupModel.fromJson(Map<String, dynamic>.from(m)))
        .toList(growable: false);
  }

  @override
  Future<Group> create(String name) async {
    final res = await _client.post('/groups', data: {'name': name});
    _check(res.success, res.message);
    return _group(res.data);
  }

  @override
  Future<Group> get(int id) async {
    final res = await _client.get('/groups/$id');
    _check(res.success, res.message);
    return _group(res.data);
  }

  @override
  Future<void> rename(int id, String name) async {
    final res = await _client.patch('/groups/$id', data: {'name': name});
    _check(res.success, res.message);
  }

  @override
  Future<void> delete(int id) async {
    final res = await _client.delete('/groups/$id');
    _check(res.success, res.message);
  }

  @override
  Future<GroupInvite> createInvite(int id) async {
    final res = await _client.post('/groups/$id/invite');
    _check(res.success, res.message);
    final data = res.data is Map ? res.data as Map : const {};
    final code = data['code']?.toString() ?? '';
    if (code.isEmpty) throw const ServerException('error_request_failed');
    return GroupInvite(code: code, url: data['url']?.toString() ?? '');
  }

  @override
  Future<void> disableInvite(int id) async {
    final res = await _client.delete('/groups/$id/invite');
    _check(res.success, res.message);
  }

  @override
  Future<int> join(String code) async {
    final res = await _client.post('/groups/join', data: {'code': code});
    _check(res.success, res.message);
    final data = res.data is Map ? res.data as Map : const {};
    final raw = data['group'] is Map ? (data['group'] as Map)['id'] : (data['groupId'] ?? data['id']);
    final id = raw is num ? raw.toInt() : int.tryParse('$raw');
    if (id == null) throw const ServerException('invalid_invite');
    return id;
  }

  @override
  Future<void> removeMember(int groupId, int userId) async {
    final res = await _client.delete('/groups/$groupId/members/$userId');
    _check(res.success, res.message);
  }

  Group _group(dynamic data) {
    final map = data is Map && data['group'] is Map ? data['group'] : data;
    if (map is! Map) throw const ServerException('error_request_failed');
    return GroupModel.fromJson(Map<String, dynamic>.from(map));
  }

  static void _check(bool success, String? message) {
    if (!success) throw ServerException(message ?? 'error_request_failed');
  }
}
