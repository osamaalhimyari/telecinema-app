import 'package:equatable/equatable.dart';

import '../../../domain/entities/room_type.dart';

class CreateRoomFormState extends Equatable {
  const CreateRoomFormState({
    this.type = RoomType.torrent,
    this.videoPath,
    this.videoName,
    this.category,
    this.reactions = const <String>[],
    this.reactionsExpanded = false,
    this.uploadToServer = false,
    this.groupId,
  });

  final RoomType type;

  /// The group the room is created in (required to submit).
  final int? groupId;
  final String? videoPath;
  final String? videoName;
  final String? category;
  final List<String> reactions;

  /// For a `local` room: whether to also upload the picked file to the server so
  /// viewers without their own copy can stream it online. Off by default — the
  /// point of a local room is to avoid uploading.
  final bool uploadToServer;

  /// Whether the (large) emoji picker grid is expanded. Collapsed by default to
  /// keep the form compact; the chosen reactions still show above it.
  final bool reactionsExpanded;

  CreateRoomFormState copyWith({
    RoomType? type,
    String? videoPath,
    String? videoName,
    String? category,
    List<String>? reactions,
    bool? reactionsExpanded,
    bool? uploadToServer,
    int? groupId,
    bool clearVideo = false,
    bool clearCategory = false,
  }) {
    return CreateRoomFormState(
      type: type ?? this.type,
      videoPath: clearVideo ? null : (videoPath ?? this.videoPath),
      videoName: clearVideo ? null : (videoName ?? this.videoName),
      category: clearCategory ? null : (category ?? this.category),
      reactions: reactions ?? this.reactions,
      reactionsExpanded: reactionsExpanded ?? this.reactionsExpanded,
      uploadToServer: uploadToServer ?? this.uploadToServer,
      groupId: groupId ?? this.groupId,
    );
  }

  @override
  List<Object?> get props => [
    type,
    videoPath,
    videoName,
    category,
    reactions,
    reactionsExpanded,
    uploadToServer,
    groupId,
  ];
}
