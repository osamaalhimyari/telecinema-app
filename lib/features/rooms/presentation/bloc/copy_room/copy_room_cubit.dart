import 'package:flutter_bloc/flutter_bloc.dart';

import '/logic/storage/key_value_storage.dart';
import '/logic/storage/shared_prefs_storage.dart';
import '../../../domain/usecases/copy_shared_room_usecase.dart';
import '../../../domain/usecases/get_shared_room_usecase.dart';
import 'copy_room_state.dart';

/// The "Copy room" page opened from a `/r/<token>` link: loads the shared
/// room's preview, lets the user pick one of their groups and copies the room
/// there. The chosen group is remembered as the last used one, like Create
/// Room.
class CopyRoomCubit extends Cubit<CopyRoomState> {
  CopyRoomCubit(this._getShared, this._copy, this._storage, {required this.token})
    : super(const CopyRoomState());

  final GetSharedRoomUseCase _getShared;
  final CopySharedRoomUseCase _copy;
  final KeyValueStorage _storage;
  final String token;

  Future<void> load() async {
    emit(state.copyWith(status: CopyRoomStatus.loading, clearError: true));
    final result = await _getShared(token);
    if (isClosed) return;
    result.fold(
      (f) => emit(state.copyWith(status: CopyRoomStatus.failure, errorKey: f.message)),
      (preview) => emit(state.copyWith(status: CopyRoomStatus.ready, preview: preview)),
    );
  }

  void setGroup(int groupId) => emit(state.copyWith(groupId: groupId));

  /// The group to preselect among [myGroupIds]: the user's pick, else the last
  /// used group, else the only group. Null when none applies.
  int? effectiveGroupId(List<int> myGroupIds) {
    final last = int.tryParse(_storage.getString(StorageKeys.lastGroupId) ?? '');
    for (final candidate in [state.groupId, last]) {
      if (candidate != null && myGroupIds.contains(candidate)) return candidate;
    }
    return myGroupIds.length == 1 ? myGroupIds.first : null;
  }

  Future<void> copyTo(int groupId) async {
    if (state.copying) return;
    emit(state.copyWith(copying: true, clearError: true));
    final result = await _copy(CopySharedRoomParams(token: token, groupId: groupId));
    if (isClosed) return;
    result.fold(
      (f) => emit(state.copyWith(copying: false, errorKey: f.message)),
      (room) {
        _storage.setString(StorageKeys.lastGroupId, '$groupId');
        emit(state.copyWith(copying: false, copiedSlug: room.slug));
      },
    );
  }
}
