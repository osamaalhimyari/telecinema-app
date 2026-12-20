import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../bloc/watch_cubit.dart';
import '../bloc/watch_state.dart';
import 'add_next_episode.dart';

bool _navChanged(WatchState a, WatchState b) =>
    a.episodes != b.episodes ||
    a.room != b.room ||
    a.canControl != b.canControl ||
    a.episodeTask != b.episodeTask ||
    a.permissions != b.permissions ||
    a.hostUserIds != b.hostUserIds ||
    a.myUserId != b.myUserId;

/// On the last video, "next" adds the next episode (qualities window) when
/// this viewer may add one.
bool _nextAdds(WatchState s) => s.nextEpisode == null && canAddNextEpisode(s);

/// The arrows show in a series room with more than one video, or when the
/// next episode can be added.
bool _showArrows(WatchState s) =>
    (s.room?.isSeries == true && s.episodes.length >= 2) || _nextAdds(s);

bool _prevEnabled(WatchState s) => s.canControl && s.previousEpisode != null;

bool _nextEnabled(WatchState s) => (s.canControl && s.nextEpisode != null) || _nextAdds(s);

String _nextTip(BuildContext context, WatchState s) {
  if (_nextAdds(s)) {
    return context
        .tr(TranslationKeys.roomEpisodeAddNext)
        .replaceAll('{episode}', latestEpisodeFor(s)?.label ?? '');
  }
  return context.tr(s.canControl ? TranslationKeys.roomEpisodeNext : TranslationKeys.roomHostOnlyLocked);
}

String _prevTip(BuildContext context, WatchState s) =>
    context.tr(s.canControl ? TranslationKeys.roomEpisodePrev : TranslationKeys.roomHostOnlyLocked);

Future<void> _go(BuildContext context, {required bool next}) async {
  final cubit = context.read<WatchCubit>();
  final String? error;
  if (next && _nextAdds(cubit.state)) {
    error = await addNextEpisode(context, cubit, loadingDialog: true);
  } else {
    error = await (next ? cubit.playNextEpisode() : cubit.playPreviousEpisode());
  }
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
        if (!_showArrows(state)) return const SizedBox.shrink();
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: _prevTip(context, state),
              onPressed: _prevEnabled(state) ? () => _go(context, next: false) : null,
              icon: const Icon(Icons.skip_previous_rounded),
            ),
            IconButton(
              tooltip: _nextTip(context, state),
              onPressed: _nextEnabled(state) ? () => _go(context, next: true) : null,
              icon: const Icon(Icons.skip_next_rounded),
            ),
          ],
        );
      },
    );
  }
}

/// Fullscreen: the same two buttons as 38×38 circles, stacked in a column
/// or side by side in a row ([axis]) for the fullscreen control panel.
class FullscreenEpisodeNavButtons extends StatelessWidget {
  const FullscreenEpisodeNavButtons({super.key, this.axis = Axis.vertical});

  final Axis axis;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WatchCubit, WatchState>(
      buildWhen: _navChanged,
      builder: (context, state) {
        if (!_showArrows(state)) return const SizedBox.shrink();
        Widget circle(IconData icon, String tip, bool enabled, VoidCallback onTap) => Padding(
          padding: axis == Axis.vertical
              ? const EdgeInsets.only(bottom: 10)
              : const EdgeInsetsDirectional.only(end: 10),
          child: Tooltip(
            message: tip,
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
        return Flex(
          direction: axis,
          mainAxisSize: MainAxisSize.min,
          children: [
            circle(
              Icons.skip_previous_rounded,
              _prevTip(context, state),
              _prevEnabled(state),
              () => _go(context, next: false),
            ),
            circle(
              Icons.skip_next_rounded,
              _nextTip(context, state),
              _nextEnabled(state),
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
        // Hidden for a viewer who can neither switch nor add.
        if (!_showArrows(state) || (!state.canControl && !_nextAdds(state))) {
          return const SizedBox.shrink();
        }
        Widget arrow(IconData icon, String tip, bool show, bool next) => show
            ? Tooltip(
                message: tip,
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
                arrow(Icons.skip_previous_rounded, _prevTip(context, state), _prevEnabled(state), false),
                arrow(Icons.skip_next_rounded, _nextTip(context, state), _nextEnabled(state), true),
              ],
            ),
          ),
        );
      },
    );
  }
}
