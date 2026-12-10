import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/errors/exceptions.dart';
import '../../data/datasources/groups_remote_datasource.dart';
import '../../domain/entities/group.dart';
import 'groups_state.dart';

/// App-wide list of the signed-in user's groups. Shared by the Groups tab, the
/// Create Room group picker, the favorite heart's group sheet and the room's
/// "Move to group" action. Loaded on sign-in, reset on sign-out.
///
/// Mutations throw [ServerException] (with a translatable key) so the calling
/// widget can show it; the list is refreshed after each success.
class GroupsCubit extends Cubit<GroupsState> {
  GroupsCubit(this._remote) : super(const GroupsState());

  final GroupsRemoteDataSource _remote;

  Future<void> load() async {
    emit(state.copyWith(status: GroupsStatus.loading, clearError: true));
    try {
      final groups = await _remote.list();
      emit(state.copyWith(status: GroupsStatus.success, groups: groups, clearError: true));
    } on ServerException catch (e) {
      emit(state.copyWith(status: GroupsStatus.failure, errorKey: e.message));
    } catch (_) {
      emit(state.copyWith(status: GroupsStatus.failure, errorKey: 'error_unknown'));
    }
  }

  Future<Group> create(String name) async {
    final group = await _remote.create(name.trim());
    await load();
    return state.byId(group.id) ?? group;
  }

  /// Accepts a bare code or a full `…/join/<code>` link. Returns the group id.
  Future<int> join(String codeOrLink) async {
    final id = await _remote.join(parseInviteCode(codeOrLink));
    await load();
    return id;
  }

  /// Joins a public group (no invite code). Returns the joined group.
  Future<Group> joinPublic(int id) async {
    final group = await _remote.joinPublic(id);
    await load();
    return state.byId(group.id) ?? group;
  }

  /// Owner only: switches the group between public and private.
  Future<void> setPublic(int id, {required bool isPublic}) async {
    await _remote.setPublic(id, isPublic: isPublic);
    await load();
  }

  /// Mutes / unmutes a group for the signed-in member. Optimistic: the list
  /// flips at once and rolls back (rethrowing) if the server refuses.
  Future<bool> setMuted(int id, {required bool muted}) async {
    final before = state.byId(id)?.muted;
    _patchMuted(id, muted);
    try {
      final result = await _remote.setMuted(id, muted: muted);
      if (result != muted) _patchMuted(id, result);
      return result;
    } catch (_) {
      if (before != null) _patchMuted(id, before);
      rethrow;
    }
  }

  void _patchMuted(int id, bool muted) {
    if (state.byId(id) == null) return;
    emit(state.copyWith(groups: [
      for (final g in state.groups) g.id == id ? g.copyWith(muted: muted) : g,
    ]));
  }

  Future<void> rename(int id, String name) async {
    await _remote.rename(id, name.trim());
    await load();
  }

  Future<void> delete(int id) async {
    await _remote.delete(id);
    await load();
  }

  Future<void> removeMember(int groupId, int userId) async {
    await _remote.removeMember(groupId, userId);
    await load();
  }

  Future<Group> detail(int id) => _remote.get(id);
  Future<List<Group>> publicGroups() => _remote.listPublic();
  Future<GroupInvite> createInvite(int id) => _remote.createInvite(id);
  Future<void> disableInvite(int id) => _remote.disableInvite(id);

  void reset() => emit(const GroupsState());

  /// `https://host/join/AbC123` → `AbC123`; a bare code is returned trimmed.
  static String parseInviteCode(String input) {
    final v = input.trim();
    final i = v.lastIndexOf('/join/');
    if (i < 0) return v;
    final rest = v.substring(i + '/join/'.length);
    final end = rest.indexOf(RegExp(r'[/?#]'));
    return end < 0 ? rest : rest.substring(0, end);
  }
}
