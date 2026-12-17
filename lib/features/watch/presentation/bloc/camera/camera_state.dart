import 'dart:ui';

import 'package:equatable/equatable.dart';

/// A camera of somebody else in the room, as shown on this phone.
class CameraTile extends Equatable {
  const CameraTile({
    required this.id,
    required this.name,
    required this.width,
    required this.height,
    required this.rotation,
    this.textureId,
  });

  final String id;
  final String name;
  final int width;
  final int height;

  /// Clockwise degrees to turn the picture upright.
  final int rotation;

  /// The texture its decoder draws into; null while hidden or starting.
  final int? textureId;

  /// Width / height once turned upright.
  double get aspect {
    final upright = rotation % 180 == 0 ? width / height : height / width;
    return upright.isFinite && upright > 0 ? upright : 4 / 3;
  }

  CameraTile copyWith({String? name, int? width, int? height, int? rotation, int? textureId, bool clearTexture = false}) =>
      CameraTile(
        id: id,
        name: name ?? this.name,
        width: width ?? this.width,
        height: height ?? this.height,
        rotation: rotation ?? this.rotation,
        textureId: clearTexture ? null : (textureId ?? this.textureId),
      );

  @override
  List<Object?> get props => [id, name, width, height, rotation, textureId];
}

enum CameraNotice { none, full, off, permission, failed }

class CameraState extends Equatable {
  const CameraState({
    this.allowed = true,
    this.max = 4,
    this.myOn = false,
    this.starting = false,
    this.front = true,
    this.previewVersion = 0,
    this.cameras = const [],
    this.hidden = const {},
    this.floating = const {},
    this.big,
    this.notice = CameraNotice.none,
    this.noticeSeq = 0,
  });

  /// Cameras are allowed on this site (Admin → Settings).
  final bool allowed;
  final int max;

  /// My camera is on (sending).
  final bool myOn;
  final bool starting;

  /// Front camera (else back).
  final bool front;

  /// Changes when my preview controller is replaced.
  final int previewVersion;

  /// Other people's cameras, in the order they were turned on.
  final List<CameraTile> cameras;

  /// Cameras I hid (not received).
  final Set<String> hidden;

  /// Cameras dragged out of the group: id → position (fractions of the screen).
  final Map<String, Offset> floating;

  /// The camera shown big (double tap); 'me' for my own.
  final String? big;

  /// The last message to show (with [noticeSeq] to show it once).
  final CameraNotice notice;
  final int noticeSeq;

  List<CameraTile> get visible => [for (final c in cameras) if (!hidden.contains(c.id)) c];

  /// Anything to show in the camera area (my own counts).
  bool get anyOn => myOn || visible.isNotEmpty;

  CameraState copyWith({
    bool? allowed,
    int? max,
    bool? myOn,
    bool? starting,
    bool? front,
    int? previewVersion,
    List<CameraTile>? cameras,
    Set<String>? hidden,
    Map<String, Offset>? floating,
    String? big,
    bool clearBig = false,
    CameraNotice? notice,
  }) => CameraState(
    allowed: allowed ?? this.allowed,
    max: max ?? this.max,
    myOn: myOn ?? this.myOn,
    starting: starting ?? this.starting,
    front: front ?? this.front,
    previewVersion: previewVersion ?? this.previewVersion,
    cameras: cameras ?? this.cameras,
    hidden: hidden ?? this.hidden,
    floating: floating ?? this.floating,
    big: clearBig ? null : (big ?? this.big),
    notice: notice ?? this.notice,
    noticeSeq: notice != null ? noticeSeq + 1 : noticeSeq,
  );

  @override
  List<Object?> get props => [
    allowed,
    max,
    myOn,
    starting,
    front,
    previewVersion,
    cameras,
    hidden,
    floating,
    big,
    notice,
    noticeSeq,
  ];
}
