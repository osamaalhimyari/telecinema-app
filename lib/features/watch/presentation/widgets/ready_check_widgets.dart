import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/features/groups/presentation/widgets/person_avatar.dart';
import '../../domain/entities/room_extras.dart';
import '../bloc/watch_cubit.dart';
import '../bloc/watch_state.dart';

bool _readyButtonState(WatchState a, WatchState b) =>
    (a.readyCheck == null) != (b.readyCheck == null) ||
    a.canControl != b.canControl;

/// Portrait variant — starts a "everyone ready?" check. Disabled while one is
/// running, and (with a lock tooltip) for non-hosts in a host-only room.
class ReadyCheckButton extends StatelessWidget {
  const ReadyCheckButton({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WatchCubit, WatchState>(
      buildWhen: _readyButtonState,
      builder: (context, state) {
        final running = state.readyCheck != null;
        return IconButton(
          tooltip: context.tr(
            state.canControl
                ? TranslationKeys.roomReadyCheck
                : TranslationKeys.roomHostOnlyLocked,
          ),
          isSelected: running,
          onPressed: running || !state.canControl
              ? null
              : context.read<WatchCubit>().startReadyCheck,
          icon: const Icon(Icons.how_to_reg_outlined),
          selectedIcon: const Icon(Icons.how_to_reg_rounded),
        );
      },
    );
  }
}

/// Fullscreen variant — a 38×38 circle matching the other fullscreen buttons.
class FullscreenReadyButton extends StatelessWidget {
  const FullscreenReadyButton({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WatchCubit, WatchState>(
      buildWhen: _readyButtonState,
      builder: (context, state) {
        final running = state.readyCheck != null;
        final enabled = !running && state.canControl;
        return Tooltip(
          message: context.tr(
            state.canControl
                ? TranslationKeys.roomReadyCheck
                : TranslationKeys.roomHostOnlyLocked,
          ),
          child: GestureDetector(
            onTap: enabled ? context.read<WatchCubit>().startReadyCheck : null,
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: running
                    ? context.colors.primary.withValues(alpha: 0.9)
                    : Colors.black.withValues(alpha: 0.45),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.how_to_reg_outlined,
                size: 20,
                color: enabled || running ? Colors.white : Colors.white38,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The running ready check, as a small card inside the player: who asked, a
/// countdown, every viewer with ✓ / ✗ / waiting, my "I'm ready" / "Not yet"
/// answer, and — for the starter — "Start anyway" / "Cancel".
class ReadyCheckPanel extends StatelessWidget {
  const ReadyCheckPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WatchCubit, WatchState>(
      buildWhen: (a, b) => a.readyCheck != b.readyCheck,
      builder: (context, state) {
        final check = state.readyCheck;
        if (check == null) return const SizedBox.shrink();
        return SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(8),
              // Shrinks (never overflows) when the player is short — e.g.
              // the keyboard is up or the chat divider is dragged high.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _ReadyCard(check: check),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ReadyCard extends StatefulWidget {
  const _ReadyCard({required this.check});

  final ReadyCheck check;

  @override
  State<_ReadyCard> createState() => _ReadyCardState();
}

class _ReadyCardState extends State<_ReadyCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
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
    final cubit = context.read<WatchCubit>();
    final check = widget.check;
    final left = check.endsAt
        .difference(DateTime.now())
        .inSeconds
        .clamp(0, 60);
    final countdown = '${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}';
    final mine = cubit.myReadyAnswer;
    final starter = cubit.isReadyStarter;
    final readyCount = check.users.where((u) => u.ready == true).length;
    final title = context
        .tr(TranslationKeys.roomReadyAsk)
        .replaceAll(
          '{name}',
          check.byName.trim().isEmpty ? '?' : check.byName.trim(),
        );

    final buttonStyle = ButtonStyle(
      visualDensity: VisualDensity.compact,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12),
      ),
      minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
    );

    return Container(
      constraints: const BoxConstraints(maxWidth: 320),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.how_to_reg_rounded,
                size: 18,
                color: context.colors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$readyCount/${check.users.length} · $countdown',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 64),
            child: SingleChildScrollView(
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final u in check.users) _ViewerChip(entry: u)],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: mine == true
                    ? FilledButton.icon(
                        style: buttonStyle,
                        onPressed: () => cubit.answerReady(true),
                        icon: const Icon(Icons.check_rounded, size: 16),
                        label: Text(context.tr(TranslationKeys.roomImReady)),
                      )
                    : OutlinedButton.icon(
                        style: buttonStyle.copyWith(
                          foregroundColor: const WidgetStatePropertyAll(
                            Colors.white,
                          ),
                          side: const WidgetStatePropertyAll(
                            BorderSide(color: Colors.white38),
                          ),
                        ),
                        onPressed: () => cubit.answerReady(true),
                        icon: const Icon(Icons.check_rounded, size: 16),
                        label: Text(context.tr(TranslationKeys.roomImReady)),
                      ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: mine == false
                    ? FilledButton.icon(
                        style: buttonStyle.copyWith(
                          backgroundColor: WidgetStatePropertyAll(
                            context.colors.error,
                          ),
                          foregroundColor: WidgetStatePropertyAll(
                            context.colors.onError,
                          ),
                        ),
                        onPressed: () => cubit.answerReady(false),
                        icon: const Icon(Icons.close_rounded, size: 16),
                        label: Text(context.tr(TranslationKeys.roomNotYet)),
                      )
                    : OutlinedButton.icon(
                        style: buttonStyle.copyWith(
                          foregroundColor: const WidgetStatePropertyAll(
                            Colors.white,
                          ),
                          side: const WidgetStatePropertyAll(
                            BorderSide(color: Colors.white38),
                          ),
                        ),
                        onPressed: () => cubit.answerReady(false),
                        icon: const Icon(Icons.close_rounded, size: 16),
                        label: Text(context.tr(TranslationKeys.roomNotYet)),
                      ),
              ),
            ],
          ),
          if (starter) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  style: buttonStyle.copyWith(
                    foregroundColor: const WidgetStatePropertyAll(
                      Colors.white70,
                    ),
                  ),
                  onPressed: cubit.cancelReadyCheck,
                  child: Text(context.tr(TranslationKeys.cancel)),
                ),
                const SizedBox(width: 4),
                TextButton(
                  style: buttonStyle.copyWith(
                    foregroundColor: WidgetStatePropertyAll(
                      context.colors.primary,
                    ),
                  ),
                  onPressed: cubit.forceReadyStart,
                  child: Text(context.tr(TranslationKeys.roomStartAnyway)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// One viewer in the ready list: avatar, short name and ✓ / ✗ / waiting.
class _ViewerChip extends StatelessWidget {
  const _ViewerChip({required this.entry});

  final ReadyEntry entry;

  @override
  Widget build(BuildContext context) {
    final name = entry.name.trim().isEmpty ? '?' : entry.name.trim();
    final chars = name.characters;
    final short = chars.length > 12 ? '${chars.take(11)}…' : name;
    final (IconData icon, Color color) = switch (entry.ready) {
      true => (Icons.check_circle_rounded, context.semantic.success),
      false => (Icons.cancel_rounded, context.colors.error),
      null => (Icons.hourglass_top_rounded, Colors.white54),
    };
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(3, 3, 8, 3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PersonAvatar(name: name, url: entry.avatarUrl, size: 18),
          const SizedBox(width: 5),
          Text(
            short,
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
          const SizedBox(width: 4),
          Icon(icon, size: 14, color: color),
        ],
      ),
    );
  }
}
