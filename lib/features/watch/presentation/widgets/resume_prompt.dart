import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../bloc/watch_cubit.dart';
import '../bloc/watch_state.dart';

/// "Continue from 47:12" / "Start over" — offered inside the player to the
/// first viewer of a room that starts fresh, when the group stopped part-way
/// last time. Continue seeks the whole room there; Start over just dismisses.
class ResumePrompt extends StatelessWidget {
  const ResumePrompt({super.key});

  static String _fmt(double seconds) {
    final d = Duration(seconds: seconds.round());
    String two(int n) => n.toString().padLeft(2, '0');
    final h = d.inHours;
    final m = two(d.inMinutes.remainder(60));
    final s = two(d.inSeconds.remainder(60));
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WatchCubit, WatchState>(
      buildWhen: (a, b) => a.resumeOffer != b.resumeOffer,
      builder: (context, state) {
        final position = state.resumeOffer;
        if (position == null) return const SizedBox.shrink();
        final cubit = context.read<WatchCubit>();
        final label = context
            .tr(TranslationKeys.roomResumeFrom)
            // Times stay left-to-right inside Arabic text.
            .replaceAll('{time}', '\u2066${_fmt(position)}\u2069');
        return SafeArea(
          child: Center(
            // Shrinks (never overflows) when the player is short.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Container(
                margin: const EdgeInsets.all(8),
                constraints: const BoxConstraints(maxWidth: 320),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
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
                        const Icon(
                          Icons.history_rounded,
                          color: Colors.white70,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            context.tr(TranslationKeys.roomResumeTitle),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 6,
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white70,
                          ),
                          onPressed: cubit.dismissResume,
                          child: Text(
                            context.tr(TranslationKeys.roomStartOver),
                          ),
                        ),
                        FilledButton(
                          onPressed: cubit.acceptResume,
                          child: Text(label),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
