import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../../domain/entities/sound_meme.dart';
import '../bloc/meme_board_cubit.dart';
import '../bloc/meme_library_cubit.dart';
import '../bloc/meme_library_state.dart';
import 'meme_add_sheet.dart';

/// The soundboard as a translucent side-panel that slides in from the right
/// over the fullscreen video, mirroring [FullscreenBookmarksPanel].
///
/// Pads are laid out in a grid rather than the portrait sheet's larger tiles:
/// in landscape the panel is a narrow strip, and the point is to keep as much
/// video visible as possible while still being able to hammer a clip.
class FullscreenSoundboardPanel extends StatelessWidget {
  const FullscreenSoundboardPanel({
    super.key,
    required this.open,
    required this.onClose,
  });

  final bool open;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final panelWidth = (width * 0.30).clamp(230.0, 320.0);

    return Align(
      alignment: Alignment.centerRight,
      child: AnimatedSlide(
        offset: open ? Offset.zero : const Offset(1, 0),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: open ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: IgnorePointer(
            ignoring: !open,
            child: SizedBox(
              width: panelWidth,
              height: double.infinity,
              child: Material(
                color: Colors.black.withValues(alpha: 0.34),
                child: SafeArea(
                  left: false,
                  child: Column(
                    children: [
                      _header(context),
                      Expanded(
                        child: BlocBuilder<MemeLibraryCubit, MemeLibraryState>(
                          builder: (context, state) => _body(context, state),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              context.tr(TranslationKeys.soundboard),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            color: Colors.white,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add_rounded, size: 20),
            tooltip: context.tr(TranslationKeys.addMeme),
            onPressed: () => MemeAddSheet.show(context),
          ),
          IconButton(
            color: Colors.white,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close_rounded),
            onPressed: onClose,
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, MemeLibraryState state) {
    if (state.memes.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            context.tr(TranslationKeys.noMemes),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 110,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1.35,
      ),
      itemCount: state.memes.length,
      itemBuilder: (context, i) => _Pad(
        meme: state.memes[i],
        downloading: state.downloading.contains(state.memes[i].id),
      ),
    );
  }
}

/// A compact pad tuned for the dark overlay: fires on press-down and restarts
/// its own flash on every press, so a stutter reads visually as a stutter.
class _Pad extends StatefulWidget {
  const _Pad({required this.meme, required this.downloading});

  final SoundMeme meme;
  final bool downloading;

  @override
  State<_Pad> createState() => _PadState();
}

class _PadState extends State<_Pad> with SingleTickerProviderStateMixin {
  late final AnimationController _flash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  void _press() {
    _flash.forward(from: 0);
    context.read<MemeBoardCubit>().press(widget.meme);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _press(),
      child: AnimatedBuilder(
        animation: _flash,
        builder: (context, child) {
          final t = Curves.easeOut.transform(_flash.value);
          return Container(
            decoration: BoxDecoration(
              color: Color.lerp(
                context.colors.primary,
                Colors.white.withValues(alpha: 0.08),
                t,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: child,
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.downloading)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70),
                )
              else
                const Icon(Icons.volume_up_rounded, size: 18, color: Colors.white70),
              const SizedBox(height: 4),
              Text(
                widget.meme.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
