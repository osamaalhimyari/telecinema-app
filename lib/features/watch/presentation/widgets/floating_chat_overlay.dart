import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/shared/user_avatar.dart';
import '/logic/identity/identity_cubit.dart';
import '../../domain/entities/chat_message.dart';
import '../bloc/watch_cubit.dart';
import 'chat_bubble.dart';

/// Live chat over the video (fullscreen, PiP, and portrait while the chat is
/// closed): each incoming message floats in
/// at the bottom-left, lingers, then fades out — so viewers can follow the chat
/// without the (hidden) messages panel. Fed by `WatchCubit.incomingChat`.
class FloatingChatOverlay extends StatefulWidget {
  const FloatingChatOverlay({
    super.key,
    required this.stream,
    this.shouldShow,
    this.maxVisible = 5,
    this.bottomPadding = 72,
  });

  final Stream<ChatMessage> stream;

  /// Asked for each message as it arrives; null shows every message.
  final bool Function(ChatMessage message)? shouldShow;

  /// Bubbles shown at once (fewer on the short portrait player).
  final int maxVisible;

  /// Space kept free above the player controls.
  final double bottomPadding;

  @override
  State<FloatingChatOverlay> createState() => _FloatingChatOverlayState();
}

class _FloatingChatOverlayState extends State<FloatingChatOverlay> {
  final _items = <_ChatBubble>[];
  StreamSubscription<ChatMessage>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.stream.listen(_add);
  }

  void _add(ChatMessage m) {
    // Float text messages and voice notes (a voice note has no text — show a
    // "🎤 Voice message" notice instead), but never a genuinely empty message.
    if (!mounted || (m.text.isEmpty && !m.isVoice)) return;
    if (!(widget.shouldShow?.call(m) ?? true)) return;
    setState(() {
      _items.add(_ChatBubble(key: UniqueKey(), message: m, mine: _isMine(m), onDone: _remove));
      if (_items.length > widget.maxVisible) _items.removeAt(0);
    });
  }

  /// My own messages float as "You" so they read apart from others'.
  bool _isMine(ChatMessage m) {
    try {
      return isMyMessage(
        m,
        myUserId: context.read<WatchCubit>().state.myUserId,
        myName: context.read<IdentityCubit>().state,
      );
    } catch (_) {
      return m.mine; // no room / identity above this overlay
    }
  }

  void _remove(Key key) {
    if (mounted) setState(() => _items.removeWhere((b) => b.key == key));
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SafeArea(
        child: Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            // Sit above the player controls / progress bar.
            padding: EdgeInsets.only(left: 12, right: 12, bottom: widget.bottomPadding),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: _items,
            ),
          ),
        ),
      ),
    );
  }
}

class _ChatBubble extends StatefulWidget {
  const _ChatBubble({required super.key, required this.message, required this.mine, required this.onDone});

  final ChatMessage message;
  final bool mine;
  final void Function(Key key) onDone;

  @override
  State<_ChatBubble> createState() => _ChatBubbleState();
}

class _ChatBubbleState extends State<_ChatBubble> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5500),
  )..forward();

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone(widget.key!);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double get _opacity {
    final t = _c.value;
    if (t < 0.06) return t / 0.06; // fade in
    if (t > 0.9) return (1 - t) / 0.1; // fade out
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    // A replayed (recorded) message is dimmed and marked with a replay icon.
    final replay = widget.message.replay;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) =>
          Opacity(opacity: (_opacity * (replay ? 0.6 : 1)).clamp(0.0, 1.0), child: child),
      child: Container(
        margin: const EdgeInsets.only(top: 5),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        constraints: const BoxConstraints(maxWidth: 320),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.38),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text.rich(
          TextSpan(
            children: [
              if (replay)
                const WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(end: 4),
                    child: Icon(Icons.replay_rounded, size: 13, color: Colors.white70),
                  ),
                ),
              TextSpan(
                text: '${widget.mine ? context.tr(TranslationKeys.chatYou) : widget.message.name}  ',
                style: TextStyle(
                  color: widget.mine ? Theme.of(context).colorScheme.primary : userColorFor(widget.message.name),
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
              if (widget.message.isVoice) ...[
                const WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: EdgeInsets.only(right: 3),
                    child: Icon(Icons.mic_rounded, size: 15, color: Colors.white),
                  ),
                ),
                TextSpan(
                  text: context.tr(TranslationKeys.voiceMessage),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ] else
                TextSpan(
                  text: widget.message.text,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
