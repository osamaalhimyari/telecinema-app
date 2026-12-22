import 'package:material_ui/material_ui.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/shared/user_avatar.dart';
import '../../domain/entities/chat_message.dart';
import 'voice_message_bubble.dart';

/// Messenger-style chat rows, shared by the vertical chat and the fullscreen
/// messages panel: my messages on the end side in a tinted bubble without a
/// name; others on the start side with their initial avatar and coloured name.

/// Whether [m] is this viewer's own message: sent from this device, else the
/// same account (two members may share a name), else — for a message from an
/// older server without account ids — the same display name.
bool isMyMessage(ChatMessage m, {int? myUserId, String? myName}) {
  if (m.mine) return true;
  if (m.userId != null && myUserId != null) return m.userId == myUserId;
  return (myName ?? '').isNotEmpty && m.name == myName;
}

/// Messages from one sender less than this apart share one name and avatar.
const _groupGap = Duration(minutes: 3);

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// Same sender, same day, close together: drawn as one group.
bool _sameGroup(ChatMessage a, ChatMessage b, bool aMine, bool bMine) {
  if (aMine != bMine) return false;
  final sameSender = (a.userId != null && b.userId != null) ? a.userId == b.userId : a.name == b.name;
  if (!sameSender || !_sameDay(a.time, b.time)) return false;
  return (b.ts - a.ts).abs() < _groupGap.inMilliseconds;
}

/// One row of a chat list: a day chip when the day changes, then the bubble.
/// [messages] is the whole list (to group with the neighbours), [mineAt]
/// answers "is message i mine".
class ChatRow extends StatelessWidget {
  const ChatRow({
    super.key,
    required this.messages,
    required this.index,
    required this.mineAt,
    this.dark = false,
    this.onRetry,
  });

  final List<ChatMessage> messages;
  final int index;
  final bool Function(int index) mineAt;
  final bool dark;
  final void Function(ChatMessage message)? onRetry;

  @override
  Widget build(BuildContext context) {
    final m = messages[index];
    final mine = mineAt(index);
    final prev = index > 0 ? messages[index - 1] : null;
    final next = index + 1 < messages.length ? messages[index + 1] : null;
    final newDay = prev == null || !_sameDay(prev.time, m.time);
    final first = prev == null || newDay || !_sameGroup(prev, m, mineAt(index - 1), mine);
    final last = next == null || !_sameGroup(m, next, mine, mineAt(index + 1));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (newDay) _DayChip(day: m.time, dark: dark),
        Padding(
          padding: EdgeInsets.only(top: first ? 6 : 1.5),
          child: ChatBubble(
            message: m,
            mine: mine,
            showSender: first,
            tailed: last,
            dark: dark,
            onRetry: onRetry,
          ),
        ),
      ],
    );
  }
}

/// One message bubble.
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    required this.message,
    required this.mine,
    this.showSender = true,
    this.tailed = true,
    this.dark = false,
    this.onRetry,
  });

  final ChatMessage message;
  final bool mine;

  /// The sender's name (others' messages, first of a group).
  final bool showSender;

  /// The small corner pointing to the sender and the avatar (last of a group).
  final bool tailed;

  /// Colours for the dark fullscreen panel over the video.
  final bool dark;

  final void Function(ChatMessage message)? onRetry;

  static const double _avatar = 28;

  @override
  Widget build(BuildContext context) {
    final m = message;
    final colors = context.colors;
    final failed = m.status == ChatStatus.failed;
    final fg = dark ? Colors.white : colors.onSurface;
    final muted = dark ? Colors.white70 : colors.onSurfaceVariant;
    final Color fill;
    if (dark) {
      fill = mine ? colors.primary.withValues(alpha: 0.42) : Colors.white.withValues(alpha: 0.12);
    } else {
      fill = mine ? Color.alphaBlend(colors.primary.withValues(alpha: 0.14), colors.surface) : colors.surface;
    }
    const big = Radius.circular(14);
    const small = Radius.circular(4);
    final radius = BorderRadiusDirectional.only(
      topStart: big,
      topEnd: big,
      bottomStart: !mine && tailed ? small : big,
      bottomEnd: mine && tailed ? small : big,
    );
    final border = failed
        ? Border.all(color: colors.error)
        : (!dark && !mine ? Border.all(color: colors.outlineVariant) : null);

    final bubble = Container(
      padding: const EdgeInsets.fromLTRB(11, 7, 11, 6),
      decoration: BoxDecoration(color: fill, borderRadius: radius, border: border),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!mine && showSender)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                m.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: userColorFor(m.name), fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
            ),
          if (m.isVoice)
            VoiceMessageBubble(message: m, dark: dark)
          else
            Text(m.text, style: TextStyle(color: fg, fontSize: 14, height: 1.35)),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            widthFactor: 1,
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    TimeOfDay.fromDateTime(m.time).format(context),
                    style: TextStyle(color: muted, fontSize: 10.5),
                  ),
                  if (mine) ...[const SizedBox(width: 4), _mark(context, muted)],
                ],
              ),
            ),
          ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, box) {
        final maxBubble = (box.maxWidth - (mine ? 40 : _avatar + 6 + 24)).clamp(120.0, 520.0);
        return Row(
          mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (!mine) ...[
              // The avatar sits beside the last bubble of a group.
              SizedBox(
                width: _avatar,
                child: tailed ? UserAvatar(name: m.name, size: _avatar) : null,
              ),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxBubble),
                child: GestureDetector(
                  onTap: failed && onRetry != null ? () => onRetry!(m) : null,
                  child: Opacity(opacity: m.status == ChatStatus.sending ? 0.6 : 1, child: bubble),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Delivery mark on my messages: a clock while sending, a double check once
  /// the room has it, "tap to retry" when it failed.
  Widget _mark(BuildContext context, Color muted) {
    switch (message.status) {
      case ChatStatus.sending:
        return Icon(Icons.schedule_rounded, size: 12, color: muted);
      case ChatStatus.sent:
        return Icon(Icons.done_all_rounded, size: 14, color: dark ? Colors.white : context.colors.primary);
      case ChatStatus.failed:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 12, color: context.colors.error),
            const SizedBox(width: 3),
            Text(
              context.tr(TranslationKeys.chatRetry),
              style: TextStyle(color: context.colors.error, fontSize: 11),
            ),
          ],
        );
    }
  }
}

/// "Today" / "Yesterday" / "Dec 20" between messages of different days.
class _DayChip extends StatelessWidget {
  const _DayChip({required this.day, required this.dark});

  final DateTime day;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(day.year, day.month, day.day);
    final diff = today.difference(d).inDays;
    final label = diff == 0
        ? context.tr(TranslationKeys.chatToday)
        : diff == 1
        ? context.tr(TranslationKeys.chatYesterday)
        : (day.year == now.year
              ? MaterialLocalizations.of(context).formatShortMonthDay(day)
              : MaterialLocalizations.of(context).formatShortDate(day));
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: 10, bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: dark ? Colors.white.withValues(alpha: 0.14) : context.colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: dark ? Colors.white70 : context.colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
