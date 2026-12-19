import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../bloc/watch_cubit.dart';
import '../bloc/watch_state.dart';

bool _navChanged(WatchState a, WatchState b) =>
    a.episodes != b.episodes ||
    a.room?.currentEpisodeId != b.room?.currentEpisodeId ||
    a.canControl != b.canControl;

Future<void> _go(BuildContext context, {required bool next}) async {
  final cubit = context.read<WatchCubit>();
  final error = await (next ? cubit.playNextEpisode() : cubit.playPreviousEpisode());
  if (error != null && context.mounted) context.showSnack(context.tr(error));
}

/// Portrait: previous / next episode buttons for the room's control row.
/// Only in a series room with more than one episode; disabled at the ends and
/// (with the host-only tooltip) for non-hosts in a host-only room.
class EpisodeNavButtons extends StatelessWidget {
  const EpisodeNavButtons({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WatchCubit, WatchState>(
      buildWhen: _navChanged,
      builder: (context, state) {
        if (state.room?.isSeries != true || state.episodes.length < 2) {
          return const SizedBox.shrink();
        }
        final locked = !state.canControl;
        String tip(String key) =>
            context.tr(locked ? TranslationKeys.roomHostOnlyLocked : key);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: tip(TranslationKeys.roomEpisodePrev),
              onPressed: locked || state.previousEpisode == null
                  ? null
                  : () => _go(context, next: false),
              icon: const Icon(Icons.skip_previous_rounded),
            ),
            IconButton(
              tooltip: tip(TranslationKeys.roomEpisodeNext),
              onPressed: locked || state.nextEpisode == null
                  ? null
                  : () => _go(context, next: true),
              icon: const Icon(Icons.skip_next_rounded),
            ),
          ],
        );
      },
    );
  }
}

/// Fullscreen: the same two buttons as 38×38 circles, stacked for the
/// fullscreen control column.
class FullscreenEpisodeNavButtons extends StatelessWidget {
  const FullscreenEpisodeNavButtons({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WatchCubit, WatchState>(
      buildWhen: _navChanged,
      builder: (context, state) {
        if (state.room?.isSeries != true || state.episodes.length < 2) {
          return const SizedBox.shrink();
        }
        final locked = !state.canControl;
        Widget circle(IconData icon, String key, bool enabled, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Tooltip(
            message: context.tr(locked ? TranslationKeys.roomHostOnlyLocked : key),
            child: GestureDetector(
              onTap: enabled ? onTap : null,
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.45),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 20, color: enabled ? Colors.white : Colors.white38),
              ),
            ),
          ),
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            circle(
              Icons.skip_previous_rounded,
              TranslationKeys.roomEpisodePrev,
              !locked && state.previousEpisode != null,
              () => _go(context, next: false),
            ),
            circle(
              Icons.skip_next_rounded,
              TranslationKeys.roomEpisodeNext,
              !locked && state.nextEpisode != null,
              () => _go(context, next: true),
            ),
          ],
        );
      },
    );
  }
}

/// Over the video: previous episode at the left edge, next at the right edge.
/// Only in a series room, only the directions that exist, and not for a
/// non-host in a host-only room. Shown and hidden with the player's controls
/// (see [VideoSurface]); the empty middle lets taps through to the player.
class EpisodeEdgeArrows extends StatelessWidget {
  const EpisodeEdgeArrows({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WatchCubit, WatchState>(
      buildWhen: _navChanged,
      builder: (context, state) {
        if (state.room?.isSeries != true || state.episodes.length < 2 || !state.canControl) {
          return const SizedBox.shrink();
        }
        Widget arrow(IconData icon, String key, bool show, bool next) => show
            ? Tooltip(
                message: context.tr(key),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _go(context, next: next),
                  child: Container(
                    width: 40,
                    height: 60,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                    ),
                    child: Icon(icon, size: 26, color: Colors.white),
                  ),
                ),
              )
            : const SizedBox(width: 40);
        return Align(
          alignment: Alignment.center,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                arrow(Icons.skip_previous_rounded, TranslationKeys.roomEpisodePrev, state.previousEpisode != null, false),
                arrow(Icons.skip_next_rounded, TranslationKeys.roomEpisodeNext, state.nextEpisode != null, true),
              ],
            ),
          ),
        );
      },
    );
  }
}
