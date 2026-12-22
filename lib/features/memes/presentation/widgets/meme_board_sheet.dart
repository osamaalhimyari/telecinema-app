import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../../domain/entities/sound_meme.dart';
import '../bloc/meme_board_cubit.dart';
import '../bloc/meme_library_cubit.dart';
import '../bloc/meme_library_state.dart';
import 'meme_add_sheet.dart';
import 'meme_pad.dart';

/// The in-room soundboard. Every pad fires on **all** devices in the room at
/// once; tapping the same pad rapidly stutters it, which is the whole point.
///
/// Opened from the room's control row, mirroring how the bookmark button opens
/// its list panel.
class MemeBoardSheet extends StatelessWidget {
  const MemeBoardSheet._();

  /// Shows the board. Requires a [MemeBoardCubit] above [context] — the room
  /// provides one — so the sheet can be closed without stopping playback.
  static Future<void> show(BuildContext context) {
    final board = context.read<MemeBoardCubit>();
    final library = context.read<MemeLibraryCubit>();
    // The board is where a stale library is most visible, so take the chance to
    // catch up if the launch fetch failed.
    library.ensureFresh();

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => MultiBlocProvider(
        providers: [
          BlocProvider<MemeBoardCubit>.value(value: board),
          BlocProvider<MemeLibraryCubit>.value(value: library),
        ],
        child: const MemeBoardSheet._(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      maxChildSize: 0.9,
      minChildSize: 0.35,
      builder: (context, scrollController) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: BlocBuilder<MemeLibraryCubit, MemeLibraryState>(
          builder: (context, state) => CustomScrollView(
            controller: scrollController,
            slivers: [
              SliverToBoxAdapter(child: _header(context, state)),
              if (state.memes.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _empty(context, state),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.only(bottom: 24),
                  sliver: SliverGrid(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 130,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 1.15,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, i) => _pad(context, state, state.memes[i]),
                      childCount: state.memes.length,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, MemeLibraryState state) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            context.tr(TranslationKeys.soundboard),
            style: context.text.titleLarge,
          ),
        ),
        if (state.isRefreshing)
          const Padding(
            padding: EdgeInsets.only(right: 8),
            child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        IconButton.filledTonal(
          tooltip: context.tr(TranslationKeys.addMeme),
          onPressed: () => MemeAddSheet.show(context),
          icon: const Icon(Icons.add_rounded),
        ),
      ],
    ),
  );

  Widget _empty(BuildContext context, MemeLibraryState state) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.graphic_eq_rounded,
          size: 46,
          color: context.colors.outline,
        ),
        const SizedBox(height: 12),
        Text(
          context.tr(TranslationKeys.noMemes),
          textAlign: TextAlign.center,
          style: context.text.bodyMedium?.copyWith(color: context.colors.outline),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => MemeAddSheet.show(context),
          icon: const Icon(Icons.mic_rounded),
          label: Text(context.tr(TranslationKeys.addMeme)),
        ),
      ],
    ),
  );

  Widget _pad(BuildContext context, MemeLibraryState state, SoundMeme meme) => MemePad(
    meme: meme,
    downloading: state.downloading.contains(meme.id),
    cached: state.cachedIds.contains(meme.id),
    onPressed: () => context.read<MemeBoardCubit>().press(meme),
  );
}
