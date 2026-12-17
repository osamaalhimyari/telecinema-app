import 'package:equatable/equatable.dart';

class ChatDividerState extends Equatable {
  const ChatDividerState({this.fraction = 0.35, this.chatHidden = false, this.fullCall = false});

  final double fraction;

  /// The chat box is hidden (portrait); the cameras take its space.
  final bool chatHidden;

  /// Cameras fill the room; the movie plays in a small window.
  final bool fullCall;

  ChatDividerState copyWith({double? fraction, bool? chatHidden, bool? fullCall}) => ChatDividerState(
    fraction: fraction ?? this.fraction,
    chatHidden: chatHidden ?? this.chatHidden,
    fullCall: fullCall ?? this.fullCall,
  );

  @override
  List<Object?> get props => [fraction, chatHidden, fullCall];
}
