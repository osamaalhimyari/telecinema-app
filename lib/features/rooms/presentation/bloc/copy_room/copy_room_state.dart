import 'package:equatable/equatable.dart';

import '../../../domain/entities/room_share.dart';

enum CopyRoomStatus { loading, ready, failure }

class CopyRoomState extends Equatable {
  const CopyRoomState({
    this.status = CopyRoomStatus.loading,
    this.preview,
    this.groupId,
    this.copying = false,
    this.errorKey,
    this.copiedSlug,
  });

  final CopyRoomStatus status;
  final SharedRoomPreview? preview;

  /// The group the user picked. Null until they pick one; the page then shows
  /// the default (last used group, else the only group).
  final int? groupId;
  final bool copying;

  /// Load error (failure status) or the last copy error (shown as a snack).
  final String? errorKey;

  /// Slug of the new room once the copy succeeded.
  final String? copiedSlug;

  CopyRoomState copyWith({
    CopyRoomStatus? status,
    SharedRoomPreview? preview,
    int? groupId,
    bool? copying,
    String? errorKey,
    bool clearError = false,
    String? copiedSlug,
  }) {
    return CopyRoomState(
      status: status ?? this.status,
      preview: preview ?? this.preview,
      groupId: groupId ?? this.groupId,
      copying: copying ?? this.copying,
      errorKey: clearError ? null : (errorKey ?? this.errorKey),
      copiedSlug: copiedSlug ?? this.copiedSlug,
    );
  }

  @override
  List<Object?> get props => [status, preview, groupId, copying, errorKey, copiedSlug];
}
