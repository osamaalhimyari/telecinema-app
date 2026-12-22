import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../bloc/meme_board_cubit.dart';
import '../bloc/meme_board_state.dart';
import 'meme_board_sheet.dart';

/// The in-room soundboard entry point, sitting in the control row beside the
/// bookmark and download buttons. Pulses whenever a clip fires — including one
/// someone else pressed — so the room can see where the noise came from.
class MemeBoardButton extends StatelessWidget {
  const MemeBoardButton({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MemeBoardCubit, MemeBoardState>(
      // Rebuild on `tick`, not on the clip id: a stutter re-presses the *same*
      // clip, and comparing ids would treat that as no change.
      buildWhen: (a, b) => a.tick != b.tick,
      builder: (context, state) => _PulsingIcon(
        tick: state.tick,
        onPressed: () => MemeBoardSheet.show(context),
      ),
    );
  }
}

class _PulsingIcon extends StatefulWidget {
  const _PulsingIcon({required this.tick, required this.onPressed});

  final int tick;
  final VoidCallback onPressed;

  @override
  State<_PulsingIcon> createState() => _PulsingIconState();
}

class _PulsingIconState extends State<_PulsingIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  );

  @override
  void didUpdateWidget(covariant _PulsingIcon old) {
    super.didUpdateWidget(old);
    if (widget.tick != old.tick) _pulse.forward(from: 0);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final t = Curves.easeOut.transform(_pulse.value);
        return Transform.scale(
          scale: 1 + (1 - t) * 0.28,
          child: IconButton(
            tooltip: context.tr(TranslationKeys.soundboard),
            onPressed: widget.onPressed,
            icon: Icon(
              Icons.graphic_eq_rounded,
              color: Color.lerp(
                context.colors.primary,
                IconTheme.of(context).color,
                t,
              ),
            ),
          ),
        );
      },
    );
  }
}
