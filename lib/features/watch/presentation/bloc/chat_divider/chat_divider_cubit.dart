import 'package:flutter_bloc/flutter_bloc.dart';

import 'chat_divider_state.dart';

class ChatDividerCubit extends Cubit<ChatDividerState> {
  ChatDividerCubit() : super(const ChatDividerState());

  /// The bottom section (chat controls + input) must be at least this tall
  /// so the input field always stays visible and the user can type.
  /// This height includes the action row, reaction strip, tabs, typing
  /// indicator, and composer area.
  static const double minBottomHeight = 260;
  static const double maxFraction = 0.7;

  /// Below this height the chat panel has room for its input field but not for
  /// reading messages.
  static const double _readablePanelHeight = 180;

  /// Height the chat panel was last laid out with.
  double panelHeight = 0;

  /// Whether the chat is too small (or hidden) to read new messages in it.
  bool get chatCollapsed => state.chatHidden || state.fullCall || panelHeight < _readablePanelHeight;

  void toggleChat() => emit(state.copyWith(chatHidden: !state.chatHidden));

  void setFullCall(bool on) => emit(state.copyWith(fullCall: on));

  void setFraction(double value, {double availableHeight = 0}) {
    final min = availableHeight > 0
        ? (minBottomHeight / availableHeight).clamp(0.0, maxFraction)
        : 0.2;
    emit(state.copyWith(fraction: value.clamp(min, maxFraction)));
  }
}
