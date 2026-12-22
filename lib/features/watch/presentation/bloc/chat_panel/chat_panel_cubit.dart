import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../watch_cubit.dart';
import 'chat_panel_state.dart';

/// Owns the chat panel's local UI state — the message input + the message-list
/// scroll controllers — so the panel can be a plain StatelessWidget (no
/// setState). Sending delegates to the room's [WatchCubit]; the controllers are
/// disposed in [close].
class ChatPanelCubit extends Cubit<ChatPanelState> {
  ChatPanelCubit(this._watch) : super(const ChatPanelState()) {
    input.addListener(_onInputChanged);
    _focusSub = _watch.chatFocusRequests.listen((fullscreen) {
      if (!fullscreen) focus.requestFocus();
    });
  }

  final WatchCubit _watch;

  final TextEditingController input = TextEditingController();
  final ScrollController scroll = ScrollController();

  /// Focus of the message field — taken when the keyboard's Enter opens chat.
  final FocusNode focus = FocusNode();
  late final StreamSubscription<bool> _focusSub;

  /// Relay "I'm typing" to the room on each keystroke (the cubit throttles +
  /// auto-clears it). `input.clear()` after a send fires this with empty text,
  /// which stops the signal.
  void _onInputChanged() => _watch.notifyTyping(input.text);

  void send() {
    final text = input.text.trim();
    if (text.isEmpty) return;
    _watch.sendChat(text);
    _watch.stopTyping();
    input.clear();
  }

  void scrollToEnd({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // The callback can fire after the panel is torn down; bail out before
      // touching the (by then disposed) scroll controller.
      if (isClosed || !scroll.hasClients) return;
      final target = scroll.position.maxScrollExtent;
      if (animate) {
        scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      } else {
        scroll.jumpTo(target);
      }
    });
  }

  @override
  Future<void> close() {
    _focusSub.cancel();
    focus.dispose();
    input.removeListener(_onInputChanged);
    input.dispose();
    scroll.dispose();
    return super.close();
  }
}
