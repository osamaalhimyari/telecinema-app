import 'package:material_ui/material_ui.dart';

import '/core/errors/exceptions.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/utils/episode_naming.dart';
import '/features/imdb/data/imdb_episode_names.dart';
import '/features/topcinema/data/topcinema_next_episode.dart';
import '/features/topcinema/presentation/widgets/topcinema_picker_sheet.dart';
import '/injections/injection.dart';
import '../../domain/entities/episode_number.dart';
import '../../domain/entities/room_extras.dart';
import '../bloc/watch_cubit.dart';
import '../bloc/watch_state.dart';

/// "Add the next episode", shared by the episodes list button and the next
/// arrows (portrait, fullscreen, video edges) when the room has no next video.

/// The latest episode number in the videos' names, in a room linked to a
/// series; null when "Add the next episode" can't be offered.
EpisodeNumber? latestEpisodeFor(WatchState state) {
  final room = state.room;
  if (room == null || (room.imdbId ?? '').isEmpty || room.category == 'movies') return null;
  // One video: its own title (`S1E1 (Pilot)`), or the room's name for a room
  // made before rooms were named after the show alone (`Show — S01E01`).
  final first = room.episodeTitle?.trim() ?? '';
  final names = state.episodes.isEmpty ? [first.isNotEmpty ? first : room.name] : state.episodes.map((e) => e.title);
  return EpisodeNumber.latest(names);
}

/// Whether this viewer may add the next episode right now: the add privilege,
/// no other video being added, and a series room with an episode number.
bool canAddNextEpisode(WatchState state) =>
    state.can(RoomAction.add) && state.episodeTask == null && latestEpisodeFor(state) != null;

bool _running = false;

/// Finds the episode after the latest one on "Direct download", shows its
/// qualities with the name, and adds the picked one (the download starts at
/// once). Null on success or when closed, else a translation key.
///
/// [onBusy] reports the look-up and the add request (the episodes list shows
/// its own spinner); [loadingDialog] shows a small waiting window during the
/// look-up instead (the arrows have nowhere else to show it).
Future<String?> addNextEpisode(
  BuildContext context,
  WatchCubit cubit, {
  ValueChanged<bool>? onBusy,
  bool loadingDialog = false,
}) async {
  final room = cubit.state.room;
  final after = latestEpisodeFor(cubit.state);
  if (room == null || after == null || _running) return null;
  // The arrow that started this may hide (player controls fade, the
  // fullscreen panel closes) during the look-up: the windows open on the
  // navigator, which stays.
  final navigator = Navigator.of(context);
  _running = true;
  try {
    onBusy?.call(true);
    // IMDb's name for the found episode is looked up in the same wait.
    String? nextName;
    final search = sl<TopcinemaNextEpisode>()
        .find(
          imdbId: room.imdbId ?? '',
          showNames: [after.showName, EpisodeNumber.parse(room.name)?.showName ?? room.name],
          season: after.season,
          episode: after.episode,
        )
        .then((f) async {
          nextName = await sl<ImdbEpisodeNames>().nameOf(room.imdbId, f.season ?? after.season, f.episode);
          return f;
        });
    if (loadingDialog && context.mounted) _showLoading(context, search);
    NextEpisodeFound found;
    try {
      found = await search;
    } catch (e) {
      return e is ServerException ? e.message : TranslationKeys.topcinemaUnavailable;
    } finally {
      onBusy?.call(false);
    }
    // The new video's title: its number and IMDb's name (`S1E2 (Cat's in the
    // Bag...)`), whatever the site calls the page.
    final title = episodeTitle(found.season ?? after.season, found.episode, nextName);
    final dialogContext = navigator.context;
    if (!dialogContext.mounted) return null;
    final picked = await showNextEpisodeDialog(
      dialogContext,
      title: title,
      sources: found.sources,
    );
    if (picked == null) return null;
    // Remembered for this show: Moby downloads the following episodes in the
    // same quality by itself. Adding by hand always asks, as here.
    sl<TopcinemaNextEpisode>().saveQuality(room.imdbId ?? '', picked.quality);
    onBusy?.call(true);
    try {
      return await cubit.addEpisodeLink(picked.url, title: picked.title);
    } finally {
      onBusy?.call(false);
    }
  } finally {
    _running = false;
  }
}

/// A waiting window that closes itself (only itself) when [task] ends.
void _showLoading(BuildContext context, Future<Object?> task) {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _LoadingDialog(task: task),
  );
}

class _LoadingDialog extends StatefulWidget {
  const _LoadingDialog({required this.task});

  final Future<Object?> task;

  @override
  State<_LoadingDialog> createState() => _LoadingDialogState();
}

class _LoadingDialogState extends State<_LoadingDialog> {
  @override
  void initState() {
    super.initState();
    widget.task.then<void>((_) {}, onError: (_) {}).whenComplete(() {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      // Remove this window itself: the qualities window may already be on top.
      if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
            const SizedBox(width: 16),
            Expanded(child: Text(context.tr(TranslationKeys.roomEpisodeFindingNext))),
          ],
        ),
      ),
    );
  }
}
