import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../bloc/watch_cubit.dart';
import '../bloc/watch_state.dart';

/// "Next episode in 8 · Cancel", over the video when it ended and the room is
/// about to move to the next episode by itself. Hidden otherwise. Cancel stops
/// it on this phone only.
class AutoNextCountdown extends StatelessWidget {
  const AutoNextCountdown({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WatchCubit, WatchState>(
      buildWhen: (a, b) => a.autoNextIn != b.autoNextIn,
      builder: (context, state) {
        final seconds = state.autoNextIn;
        if (seconds == null) return const SizedBox.shrink();
        return Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 64),
            child: Container(
              padding: const EdgeInsetsDirectional.only(start: 14, end: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.skip_next_rounded, color: Colors.white, size: 18),
                  const SizedBox(width: 6),
                  Text(
                    context.tr(TranslationKeys.autoNextIn).replaceAll('{seconds}', '$seconds'),
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  TextButton(
                    onPressed: context.read<WatchCubit>().cancelAutoNext,
                    child: Text(context.tr(TranslationKeys.cancel)),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
