import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/logic/identity/identity_cubit.dart';
import '../../domain/entities/chat_message.dart';
import '../bloc/chat_panel/chat_panel_cubit.dart';
import '../bloc/watch_cubit.dart';
import '../bloc/watch_state.dart';
import 'chat_bubble.dart';
import 'typing_indicator.dart';
import 'voice_composer.dart';

class ChatPanel extends StatelessWidget {
  const ChatPanel({super.key});

  @override
  Widget build(BuildContext context) {
    // The WatchCubit is provided by room_page above us; hand it to the panel's
    // cubit so sends can be delegated to it.
    return BlocProvider(
      create: (_) => ChatPanelCubit(context.read<WatchCubit>()),
      child: const _ChatPanelView(),
    );
  }
}

class _ChatPanelView extends StatelessWidget {
  const _ChatPanelView();

  @override
  Widget build(BuildContext context) {
    final me = context.watch<IdentityCubit>().state;
    final chat = context.read<ChatPanelCubit>();
    return Column(
      children: [
        Expanded(
          child: BlocConsumer<WatchCubit, WatchState>(
            listenWhen: (a, b) => a.messages.length != b.messages.length,
            listener: (_, _) => chat.scrollToEnd(),
            builder: (context, state) {
              if (state.messages.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      context.tr(TranslationKeys.chatEmpty),
                      textAlign: TextAlign.center,
                      style: context.text.bodyMedium,
                    ),
                  ),
                );
              }
              return ListView.builder(
                controller: chat.scroll,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                itemCount: state.messages.length,
                itemBuilder: (context, i) {
                  final m = state.messages[i];
                  // Defensive: never render a blank row (no text and no clip).
                  if (!m.isVoice && m.text.trim().isEmpty) {
                    return const SizedBox.shrink();
                  }
                  return ChatRow(
                    messages: state.messages,
                    index: i,
                    mineAt: (j) => isMyMessage(state.messages[j], myUserId: state.myUserId, myName: me),
                    onRetry: context.read<WatchCubit>().retryChat,
                  );
                },
              );
            },
          ),
        ),
        const TypingIndicator(),
        Padding(
          padding: EdgeInsets.fromLTRB(12, 6, 12, 10 + MediaQuery.of(context).viewPadding.bottom),
          // Text field + send, or tap-the-mic to record a voice message.
          child: VoiceComposer(
            input: chat.input,
            onSend: chat.send,
            field: TextField(
              controller: chat.input,
              focusNode: chat.focus,
              textInputAction: TextInputAction.send,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: context.tr(TranslationKeys.chatHint),
                isDense: true,
              ),
              onSubmitted: (_) => chat.send(),
            ),
          ),
        ),
      ],
    );
  }
}
