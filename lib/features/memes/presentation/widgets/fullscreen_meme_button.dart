import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../bloc/meme_board_cubit.dart';
import '../bloc/meme_board_state.dart';

/// Fullscreen variant of the soundboard button — a 38×38 circle matching
/// [FullscreenBookmarkButton], living in the fullscreen control stack. Fills in
/// while the panel is open, and flashes whenever a clip fires so the room can
/// see the noise land even with the panel closed.
class FullscreenMemeButton extends StatefulWidget {
  const FullscreenMemeButton({
    super.key,
    required this.open,
    required this.onTap,
  });

  final bool open;
  final VoidCallback onTap;

  @override
  State<FullscreenMemeButton> createState() => _FullscreenMemeButtonState();
}

class _FullscreenMemeButtonState extends State<FullscreenMemeButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1, // settled
  );

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<MemeBoardCubit, MemeBoardState>(
      // `tick` and not the clip id: a stutter re-presses the *same* clip, and
      // listening on the id would treat the repeat as no change.
      listenWhen: (a, b) => a.tick != b.tick,
      listener: (_, _) => _flash.forward(from: 0),
      child: AnimatedBuilder(
        animation: _flash,
        builder: (context, _) {
          final t = Curves.easeOut.transform(_flash.value);
          return Material(
            color: widget.open
                ? context.colors.primary.withValues(alpha: 0.9)
                : Color.lerp(
                    context.colors.primary.withValues(alpha: 0.9),
                    Colors.black.withValues(alpha: 0.45),
                    t,
                  ),
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              borderRadius: BorderRadius.circular(99),
              onTap: widget.onTap,
              child: Tooltip(
                message: context.tr(TranslationKeys.soundboard),
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.graphic_eq_rounded, size: 22, color: Colors.white),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
