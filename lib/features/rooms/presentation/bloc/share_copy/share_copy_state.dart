import 'package:equatable/equatable.dart';

import '../../../domain/entities/room_share.dart';

enum ShareCopyStatus { loading, ready, failure }

class ShareCopyState extends Equatable {
  const ShareCopyState({this.status = ShareCopyStatus.loading, this.link, this.errorKey});

  final ShareCopyStatus status;
  final RoomShareLink? link;
  final String? errorKey;

  @override
  List<Object?> get props => [status, link, errorKey];
}
