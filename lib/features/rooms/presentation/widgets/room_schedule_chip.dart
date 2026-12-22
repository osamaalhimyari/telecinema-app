import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';

/// "Starts 21:00" (today), "Starts Dec 10 21:00" (later) or "In 25 min"
/// (under an hour) for a room's scheduled watch time. Renders nothing once
/// [startsAt] has passed; refreshes itself so the countdown stays current.
class RoomScheduleChip extends StatefulWidget {
  const RoomScheduleChip({super.key, required this.startsAt, this.margin});

  /// Local time.
  final DateTime? startsAt;

  /// Space around the chip, only applied while it is shown.
  final EdgeInsetsGeometry? margin;

  @override
  State<RoomScheduleChip> createState() => _RoomScheduleChipState();
}

class _RoomScheduleChipState extends State<RoomScheduleChip> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(RoomScheduleChip old) {
    super.didUpdateWidget(old);
    if (old.startsAt != widget.startsAt) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Ticks every 30 s while the time is ahead; stops once it has passed.
  void _schedule() {
    _timer?.cancel();
    _timer = null;
    final at = widget.startsAt;
    if (at == null || !at.isAfter(DateTime.now())) return;
    _timer = Timer.periodic(const Duration(seconds: 30), (t) {
      if (!mounted) return;
      if (!at.isAfter(DateTime.now())) t.cancel();
      setState(() {});
    });
  }

  String _label(BuildContext context, DateTime at, DateTime now) {
    final left = at.difference(now);
    if (left < const Duration(hours: 1)) {
      final min = (left.inSeconds / 60).ceil().clamp(1, 60);
      return context.tr(TranslationKeys.roomStartsIn).replaceAll('{min}', '$min');
    }
    final loc = MaterialLocalizations.of(context);
    var time = loc.formatTimeOfDay(
      TimeOfDay.fromDateTime(at),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final sameDay = at.year == now.year && at.month == now.month && at.day == now.day;
    if (!sameDay) time = '${loc.formatShortMonthDay(at)} $time';
    return context.tr(TranslationKeys.roomStartsAt).replaceAll('{time}', time);
  }

  @override
  Widget build(BuildContext context) {
    final at = widget.startsAt;
    final now = DateTime.now();
    if (at == null || !at.isAfter(now)) return const SizedBox.shrink();
    final color = context.colors.primary;
    return Container(
      margin: widget.margin,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.schedule_rounded, size: 12, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              _label(context, at, now),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
