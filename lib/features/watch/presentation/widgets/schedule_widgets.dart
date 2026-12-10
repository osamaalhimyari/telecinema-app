import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/features/groups/presentation/widgets/person_avatar.dart';
import '../../domain/entities/room_extras.dart';
import '../bloc/watch_cubit.dart';
import '../bloc/watch_state.dart';

/// Local clock time (respecting the device's 24-hour setting), prefixed with
/// a short date when [at] isn't today. Wrapped in LTR isolates so it reads
/// correctly inside Arabic text.
String formatWatchTime(BuildContext context, DateTime at) {
  final loc = MaterialLocalizations.of(context);
  final time = loc.formatTimeOfDay(
    TimeOfDay.fromDateTime(at),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  final now = DateTime.now();
  final sameDay = at.year == now.year && at.month == now.month && at.day == now.day;
  final text = sameDay ? time : '${loc.formatShortMonthDay(at)}, $time';
  return '\u2066$text\u2069';
}

/// "In 25 min" within the hour, otherwise "Starts 21:00" (or with a date).
String startsLabel(BuildContext context, DateTime at) {
  final left = at.difference(DateTime.now());
  if (left.inMinutes < 60) {
    final min = (left.inSeconds / 60).ceil().clamp(1, 60);
    return context.tr(TranslationKeys.roomStartsIn).replaceAll('{min}', '$min');
  }
  return context
      .tr(TranslationKeys.roomStartsAt)
      .replaceAll('{time}', formatWatchTime(context, at));
}

/// Rebuilds [builder] every 20 s with the room's start time while it's still in
/// the future (null once it has passed or there is none), so countdowns tick
/// and scheduled-only UI disappears on time.
class _UpcomingStart extends StatefulWidget {
  const _UpcomingStart({required this.builder});

  final Widget Function(BuildContext context, DateTime? upcoming) builder;

  @override
  State<_UpcomingStart> createState() => _UpcomingStartState();
}

class _UpcomingStartState extends State<_UpcomingStart> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WatchCubit, WatchState>(
      buildWhen: (a, b) => a.room?.startsAt != b.room?.startsAt,
      builder: (context, state) {
        final at = state.room?.startsAt;
        final upcoming = (at != null && at.isAfter(DateTime.now())) ? at : null;
        return widget.builder(context, upcoming);
      },
    );
  }
}

/// "Starts 21:00" / "In 25 min" chip for the room header, while the scheduled
/// time is in the future.
class StartsAtChip extends StatelessWidget {
  const StartsAtChip({super.key});

  @override
  Widget build(BuildContext context) {
    return _UpcomingStart(
      builder: (context, at) {
        if (at == null) return const SizedBox.shrink();
        final color = context.colors.primary;
        return Container(
          padding: const EdgeInsetsDirectional.fromSTEB(6, 1, 8, 1),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.schedule_rounded, size: 12, color: color),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  startsLabel(context, at),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// "Who's coming" row for a scheduled room: Coming / Later (my answer
/// highlighted; tap it again to withdraw) + avatars of who's coming. Only
/// shown while the start time is in the future.
class RsvpBar extends StatelessWidget {
  const RsvpBar({super.key});

  @override
  Widget build(BuildContext context) {
    // Hidden while the keyboard is up, so typing in chat keeps its room.
    if (MediaQuery.viewInsetsOf(context).bottom > 0) return const SizedBox.shrink();
    return _UpcomingStart(
      builder: (context, at) {
        if (at == null) return const SizedBox.shrink();
        return BlocBuilder<WatchCubit, WatchState>(
          buildWhen: (a, b) => a.rsvp != b.rsvp || a.myUserId != b.myUserId,
          builder: (context, state) {
            final cubit = context.read<WatchCubit>();
            final mine = cubit.myRsvp;
            final coming = state.rsvp.where((i) => i.answer == RsvpAnswer.coming).toList();
            Future<void> answer(RsvpAnswer a) async {
              final error = await cubit.answerRsvp(a);
              if (error != null && context.mounted) context.showSnack(context.tr(error));
            }

            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: Row(
                children: [
                  _choice(
                    context,
                    label: context.tr(TranslationKeys.roomRsvpComing),
                    icon: Icons.check_rounded,
                    selected: mine == RsvpAnswer.coming,
                    onTap: state.myUserId == null ? null : () => answer(RsvpAnswer.coming),
                  ),
                  const SizedBox(width: 6),
                  _choice(
                    context,
                    label: context.tr(TranslationKeys.roomRsvpLater),
                    icon: Icons.schedule_rounded,
                    selected: mine == RsvpAnswer.later,
                    onTap: state.myUserId == null ? null : () => answer(RsvpAnswer.later),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: coming.isEmpty
                        ? Text(
                            context.tr(TranslationKeys.roomRsvpNobody),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.bodySmall?.copyWith(
                              color: context.colors.onSurfaceVariant,
                            ),
                          )
                        : Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: Tooltip(
                              message: coming.map((c) => c.name).join(', '),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AvatarStack(
                                    people: [
                                      for (final c in coming) (name: c.name, url: c.avatarUrl),
                                    ],
                                    size: 22,
                                    max: 5,
                                  ),
                                  if (coming.length > 5)
                                    Text(
                                      '+${coming.length - 5}',
                                      style: context.text.bodySmall,
                                    ),
                                ],
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _choice(
    BuildContext context, {
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback? onTap,
  }) {
    return ChoiceChip(
      label: Text(label),
      avatar: Icon(icon, size: 16),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onSelected: onTap == null ? null : (_) => onTap(),
    );
  }
}

/// Managers only: set or clear the room's scheduled watch time (date + time
/// pickers, bounded to the next 365 days).
Future<void> showScheduleSheet(BuildContext context, WatchCubit cubit) async {
  final current = cubit.state.room?.startsAt;
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(ctx.tr(TranslationKeys.roomSchedule), style: ctx.text.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              current == null
                  ? ctx.tr(TranslationKeys.roomScheduleNone)
                  : startsLabel(ctx, current),
              style: ctx.text.bodyMedium?.copyWith(color: ctx.colors.onSurfaceVariant),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.edit_calendar_rounded),
            title: Text(ctx.tr(TranslationKeys.roomScheduleSet)),
            onTap: () => Navigator.of(ctx).pop('set'),
          ),
          if (current != null)
            ListTile(
              leading: Icon(Icons.event_busy_rounded, color: ctx.colors.error),
              title: Text(
                ctx.tr(TranslationKeys.roomScheduleClear),
                style: TextStyle(color: ctx.colors.error),
              ),
              onTap: () => Navigator.of(ctx).pop('clear'),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;

  if (action == 'clear') {
    final error = await cubit.setSchedule(null);
    if (context.mounted) {
      context.showSnack(context.tr(error ?? TranslationKeys.roomScheduleCleared));
    }
    return;
  }

  final now = DateTime.now();
  final last = now.add(const Duration(days: 365));
  final initial = (current != null && current.isAfter(now)) ? current : now.add(const Duration(hours: 1));
  final date = await showDatePicker(
    context: context,
    firstDate: DateTime(now.year, now.month, now.day),
    lastDate: last,
    initialDate: initial.isAfter(last) ? last : initial,
  );
  if (date == null || !context.mounted) return;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial),
  );
  if (time == null || !context.mounted) return;
  final at = DateTime(date.year, date.month, date.day, time.hour, time.minute);
  if (!at.isAfter(DateTime.now()) || at.isAfter(last)) {
    context.showSnack(context.tr(TranslationKeys.roomScheduleOutOfRange));
    return;
  }
  final error = await cubit.setSchedule(at);
  if (context.mounted) {
    context.showSnack(context.tr(error ?? TranslationKeys.roomScheduleSaved));
  }
}
