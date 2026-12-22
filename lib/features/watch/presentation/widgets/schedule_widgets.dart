import 'dart:async';

import 'package:material_ui/material_ui.dart';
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

/// The answers in the order they are listed, with their icon and text.
const _answers = <RsvpAnswer, (IconData, String)>{
  RsvpAnswer.coming: (Icons.check_rounded, TranslationKeys.roomRsvpComing),
  RsvpAnswer.declined: (Icons.close_rounded, TranslationKeys.roomRsvpDeclined),
  RsvpAnswer.later: (Icons.schedule_rounded, TranslationKeys.roomRsvpLater),
  RsvpAnswer.pending: (Icons.hourglass_empty_rounded, TranslationKeys.roomRsvpWaiting),
};

/// Answers to an invite or to the scheduled time: my choice (tap it again to
/// withdraw) with a note, and a count of each answer that opens the full list.
/// Shown while the start time is ahead, or after an invite (the server lists
/// its answers for a day).
class RsvpBar extends StatelessWidget {
  const RsvpBar({super.key});

  @override
  Widget build(BuildContext context) {
    // Hidden while the keyboard is up, so typing in chat keeps its room.
    if (MediaQuery.viewInsetsOf(context).bottom > 0) return const SizedBox.shrink();
    return _UpcomingStart(
      builder: (context, at) => BlocBuilder<WatchCubit, WatchState>(
        buildWhen: (a, b) => a.rsvp != b.rsvp || a.myUserId != b.myUserId,
        builder: (context, state) {
          if (at == null && state.rsvp.isEmpty) return const SizedBox.shrink();
          final cubit = context.read<WatchCubit>();
          final mine = cubit.myRsvp;
          final canAnswer = state.myUserId != null && (at != null || mine != null);
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: canAnswer
                      ? SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final MapEntry(key: answer, value: (icon, label)) in _answers.entries)
                                if (answer != RsvpAnswer.pending)
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(end: 6),
                                    child: ChoiceChip(
                                      label: Text(context.tr(label)),
                                      avatar: Icon(icon, size: 16),
                                      selected: mine?.answer == answer,
                                      showCheckmark: false,
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      onSelected: (_) async {
                                        final error = await cubit.answerRsvp(answer);
                                        if (error != null && context.mounted) {
                                          context.showSnack(context.tr(error));
                                        }
                                      },
                                    ),
                                  ),
                              IconButton(
                                tooltip: context.tr(TranslationKeys.roomRsvpNote),
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.edit_note_rounded),
                                onPressed: () => _showAnswers(context, cubit, canAnswer: true),
                              ),
                            ],
                          ),
                        )
                      : Text(context.tr(TranslationKeys.roomRsvpTitle), style: context.text.bodySmall),
                ),
                if (state.rsvp.isNotEmpty)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _showAnswers(context, cubit, canAnswer: canAnswer),
                    child: Tooltip(
                      message: context.tr(TranslationKeys.roomRsvpTitle),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final MapEntry(key: answer, value: (icon, _)) in _answers.entries)
                              if (state.rsvp.where((i) => i.answer == answer).length case final n when n > 0) ...[
                                const SizedBox(width: 6),
                                Icon(icon, size: 15, color: _answerColor(context, answer)),
                                Text('$n', style: context.text.bodySmall),
                              ],
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

Color _answerColor(BuildContext context, RsvpAnswer answer) => switch (answer) {
  RsvpAnswer.coming => context.colors.primary,
  RsvpAnswer.declined => context.colors.error,
  _ => context.colors.onSurfaceVariant,
};

Future<void> _showAnswers(BuildContext context, WatchCubit cubit, {required bool canAnswer}) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => BlocProvider.value(value: cubit, child: _AnswersSheet(canAnswer: canAnswer)),
    );

/// Everyone's answer and note, updated live, and my own note.
class _AnswersSheet extends StatefulWidget {
  const _AnswersSheet({required this.canAnswer});

  final bool canAnswer;

  @override
  State<_AnswersSheet> createState() => _AnswersSheetState();
}

class _AnswersSheetState extends State<_AnswersSheet> {
  late final _note = TextEditingController(text: context.read<WatchCubit>().myRsvp?.note);
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final error = await context.read<WatchCubit>().saveRsvpNote(_note.text);
    if (!mounted) return;
    if (error == null) return Navigator.of(context).pop();
    setState(() => _busy = false);
    context.showSnack(context.tr(error));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(context.tr(TranslationKeys.roomRsvpTitle), style: context.text.titleMedium),
              ),
              if (widget.canAnswer)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _note,
                          maxLength: 200,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _busy ? null : _save(),
                          decoration: InputDecoration(
                            hintText: context.tr(TranslationKeys.roomRsvpNoteHint),
                            counterText: '',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _busy ? null : _save,
                        child: Text(context.tr(TranslationKeys.save)),
                      ),
                    ],
                  ),
                ),
              Flexible(
                child: BlocBuilder<WatchCubit, WatchState>(
                  buildWhen: (a, b) => a.rsvp != b.rsvp,
                  builder: (context, state) => ListView(
                    shrinkWrap: true,
                    children: [
                      for (final MapEntry(key: answer, value: (icon, label)) in _answers.entries)
                        for (final i in state.rsvp.where((i) => i.answer == answer))
                          ListTile(
                            leading: PersonAvatar(name: i.name, url: i.avatarUrl),
                            title: Text(i.name),
                            subtitle: i.note == null ? null : Text(i.note!),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(icon, size: 16, color: _answerColor(context, answer)),
                                const SizedBox(width: 4),
                                Text(context.tr(label), style: context.text.bodySmall),
                              ],
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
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
