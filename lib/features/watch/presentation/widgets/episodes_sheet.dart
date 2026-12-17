import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '/core/errors/exceptions.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/features/topcinema/data/topcinema_next_episode.dart';
import '/features/topcinema/presentation/widgets/topcinema_picker_sheet.dart';
import '/injections/injection.dart';
import '/routes/routes_names.dart';
import '../../domain/entities/episode_number.dart';
import '../../domain/entities/room_extras.dart';
import '../bloc/watch_cubit.dart';
import '../bloc/watch_state.dart';

/// Opens the room's episode list. Everyone sees the episodes (current one
/// marked, with where the group stopped) and may switch when allowed to
/// control playback. Adding episodes (file / link) and renaming / deleting
/// them follow the `add` / `edit` privileges (the creator may always).
Future<void> showEpisodesSheet(BuildContext context, WatchCubit cubit) {
  cubit.loadEpisodes();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => BlocProvider<WatchCubit>.value(
      value: cubit,
      child: const _EpisodesSheet(),
    ),
  );
}

String _fmtTime(double seconds) {
  final d = Duration(seconds: seconds.round());
  String two(int n) => n.toString().padLeft(2, '0');
  final h = d.inHours;
  final m = two(d.inMinutes.remainder(60));
  final s = two(d.inSeconds.remainder(60));
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

class _EpisodesSheet extends StatefulWidget {
  const _EpisodesSheet();

  @override
  State<_EpisodesSheet> createState() => _EpisodesSheetState();
}

class _EpisodesSheetState extends State<_EpisodesSheet> {
  /// Last action's error (translation key), shown inside the sheet.
  String? _error;
  bool _busy = false;

  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await action();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WatchCubit, WatchState>(
      buildWhen: (a, b) =>
          a.episodes != b.episodes ||
          a.episodeTask != b.episodeTask ||
          a.room != b.room ||
          a.hostUserIds != b.hostUserIds ||
          a.permissions != b.permissions ||
          a.myUserId != b.myUserId,
      builder: (context, state) {
        final cubit = context.read<WatchCubit>();
        // The creator may do everything; other members per their privileges.
        final canAdd = state.can(RoomAction.add);
        final canEdit = state.can(RoomAction.edit);
        final canSwitch = state.canControl;
        final task = state.episodeTask;
        final episodes = state.episodes;
        final currentId = state.room?.currentEpisodeId;
        final latest = canAdd ? _latestEpisode(state) : null;

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.tr(TranslationKeys.roomEpisodes),
                          style: context.text.titleMedium,
                        ),
                      ),
                      if (_busy)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                    child: Text(
                      context.tr(_error!),
                      style: context.text.bodySmall?.copyWith(color: context.colors.error),
                    ),
                  ),
                Flexible(
                  child: episodes.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                          child: Text(
                            context.tr(TranslationKeys.roomEpisodesEmpty),
                            style: context.text.bodyMedium?.copyWith(
                              color: context.colors.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          itemCount: episodes.length,
                          itemBuilder: (context, i) {
                            final e = episodes[i];
                            final current = e.id == currentId || (currentId == null && e.isCurrent);
                            return _EpisodeTile(
                              episode: e,
                              current: current,
                              onPlay: current || !canSwitch || _busy
                                  ? null
                                  : () => _run(() => cubit.playEpisode(e)),
                              onRename: canEdit ? () => _rename(cubit, e) : null,
                              onDelete: canEdit && !current ? () => _delete(cubit, e) : null,
                            );
                          },
                        ),
                ),
                if (task != null) _TaskRow(task: task),
                if (canAdd) ...[
                  const Divider(height: 1),
                  // The episode after the latest one, without the steps.
                  if (latest != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: FilledButton.icon(
                        onPressed: task != null || _busy ? null : () => _addNext(cubit, latest),
                        icon: const Icon(Icons.skip_next_rounded, size: 20),
                        label: Text(
                          context.tr(TranslationKeys.roomEpisodeAddNext).replaceAll('{episode}', latest.label),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  // The show's own page: pick a link there and it comes back
                  // here as a new video.
                  if ((state.room?.imdbId ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: FilledButton.tonalIcon(
                        onPressed: task != null ? null : () => _addFromShowPage(cubit),
                        icon: const Icon(Icons.movie_outlined, size: 18),
                        label: Text(
                          context.tr(TranslationKeys.roomEpisodeAddFromShow),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: task != null ? null : () => _addFile(cubit),
                            icon: const Icon(Icons.video_file_outlined, size: 18),
                            label: Text(
                              context.tr(TranslationKeys.roomEpisodeAddFile),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: task != null ? null : () => _addLink(cubit),
                            icon: const Icon(Icons.link_rounded, size: 18),
                            label: Text(
                              context.tr(TranslationKeys.roomEpisodeAddLink),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  /// The latest episode number in the videos' names, in a room linked to a
  /// series; null when "Add the next episode" can't be offered.
  static EpisodeNumber? _latestEpisode(WatchState state) {
    final room = state.room;
    if (room == null || (room.imdbId ?? '').isEmpty || room.category == 'movies') return null;
    final names = state.episodes.isEmpty ? [room.name] : state.episodes.map((e) => e.title);
    return EpisodeNumber.latest(names);
  }

  /// Finds the episode after [after] on "Direct download", then shows its
  /// qualities with the name; the picked one is downloaded at once.
  Future<void> _addNext(WatchCubit cubit, EpisodeNumber after) async {
    final room = cubit.state.room;
    if (room == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    NextEpisodeFound found;
    try {
      found = await sl<TopcinemaNextEpisode>().find(
        imdbId: room.imdbId ?? '',
        showNames: [after.showName, EpisodeNumber.parse(room.name)?.showName ?? room.name],
        season: after.season,
        episode: after.episode,
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is ServerException ? e.message : TranslationKeys.topcinemaUnavailable;
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final picked = await showNextEpisodeDialog(
      context,
      title: after.withNumber(season: found.season, episode: found.episode),
      sources: found.sources,
    );
    if (picked == null || !mounted) return;
    await _run(() => cubit.addEpisodeLink(picked.url, title: picked.title));
  }

  Future<void> _addFile(WatchCubit cubit) async {
    final file = await FilePicker.pickFile(type: FileType.video);
    final path = file?.path;
    if (path == null || !mounted) return;
    final title = await _askText(
      title: context.tr(TranslationKeys.roomEpisodeAddFile),
      label: context.tr(TranslationKeys.roomEpisodeTitleHint),
      initial: _titleFromName(file!.name),
    );
    if (title == null || !mounted) return;
    await _run(() => cubit.addEpisodeFile(path, title: title.trim(), fileName: file.name));
  }

  /// Opens the show's page in "pick a link" mode; the link chosen there is
  /// added to this room as a new video.
  Future<void> _addFromShowPage(WatchCubit cubit) async {
    final room = cubit.state.room;
    final imdbId = room?.imdbId ?? '';
    if (room == null || imdbId.isEmpty) return;
    final picked = await context.pushNamed<Map<String, String>>(
      RoutesNames.browseDetail,
      pathParameters: {'type': room.category == 'movies' ? 'movie' : 'series', 'id': imdbId},
      queryParameters: const {'pick': '1'},
    );
    final url = picked?['url'] ?? '';
    if (!mounted || url.isEmpty) return;
    final title = (picked?['title'] ?? '').trim();
    await _run(() => cubit.addEpisodeLink(url, title: title.length > 120 ? title.substring(0, 120) : title));
  }

  Future<void> _addLink(WatchCubit cubit) async {
    final titleCtl = TextEditingController();
    final urlCtl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr(TranslationKeys.roomEpisodeAddLink)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlCtl,
              autofocus: true,
              keyboardType: TextInputType.url,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: ctx.tr(TranslationKeys.roomEpisodeLinkHint)),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: titleCtl,
              maxLength: 120,
              decoration: InputDecoration(labelText: ctx.tr(TranslationKeys.roomEpisodeTitleHint)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.tr(TranslationKeys.cancel)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.tr(TranslationKeys.roomEpisodeAddConfirm)),
          ),
        ],
      ),
    );
    // Not disposed here: the dialog may still be animating out.
    final url = urlCtl.text.trim();
    final title = titleCtl.text.trim();
    if (ok != true || !mounted) return;
    if (!url.startsWith('http')) {
      setState(() => _error = TranslationKeys.roomEpisodeNeedsSource);
      return;
    }
    await _run(() => cubit.addEpisodeLink(url, title: title));
  }

  Future<void> _rename(WatchCubit cubit, Episode e) async {
    final title = await _askText(
      title: context.tr(TranslationKeys.roomEpisodeRename),
      label: context.tr(TranslationKeys.roomEpisodeTitleHint),
      initial: e.title,
    );
    if (title == null || !mounted) return;
    if (title.trim().isEmpty) {
      setState(() => _error = TranslationKeys.roomEpisodeTitleRequired);
      return;
    }
    await _run(() => cubit.renameEpisode(e.id, title));
  }

  Future<void> _delete(WatchCubit cubit, Episode e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr(TranslationKeys.roomEpisodeDelete)),
        content: Text(
          ctx.tr(TranslationKeys.roomEpisodeDeleteConfirm).replaceAll('{title}', e.title),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.tr(TranslationKeys.cancel)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ctx.colors.error),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.tr(TranslationKeys.delete)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() => cubit.deleteEpisode(e.id));
  }

  /// A one-field text dialog; null when cancelled.
  Future<String?> _askText({required String title, required String label, String initial = ''}) async {
    final ctl = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctl,
          autofocus: true,
          maxLength: 120,
          decoration: InputDecoration(labelText: label),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(ctx.tr(TranslationKeys.cancel)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctl.text),
            child: Text(ctx.tr(TranslationKeys.save)),
          ),
        ],
      ),
    );
    return result;
  }

  /// A file name without its extension, as a starting title.
  static String _titleFromName(String name) {
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    return base.length > 120 ? base.substring(0, 120) : base;
  }
}

class _EpisodeTile extends StatelessWidget {
  const _EpisodeTile({
    required this.episode,
    required this.current,
    required this.onPlay,
    required this.onRename,
    required this.onDelete,
  });

  final Episode episode;
  final bool current;
  final VoidCallback? onPlay;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final last = episode.lastPosition;
    final subtitle = current
        ? context.tr(TranslationKeys.roomEpisodeNow)
        : (last != null && last > 0)
        ? context
              .tr(TranslationKeys.roomEpisodeLastAt)
              .replaceAll('{time}', '\u2066${_fmtTime(last)}\u2069')
        : null;
    final primary = context.colors.primary;
    return ListTile(
      selected: current,
      onTap: onPlay,
      leading: CircleAvatar(
        radius: 16,
        backgroundColor: current ? primary : context.colors.surfaceContainerHighest,
        foregroundColor: current ? context.colors.onPrimary : context.colors.onSurfaceVariant,
        child: current
            ? const Icon(Icons.play_arrow_rounded, size: 18)
            : Text('${episode.position}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      ),
      title: Text(episode.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: (onRename == null && onDelete == null)
          ? null
          : PopupMenuButton<String>(
              onSelected: (v) => v == 'rename' ? onRename?.call() : onDelete?.call(),
              itemBuilder: (ctx) => [
                if (onRename != null)
                  PopupMenuItem(
                    value: 'rename',
                    child: Text(ctx.tr(TranslationKeys.roomEpisodeRename)),
                  ),
                if (onDelete != null)
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      ctx.tr(TranslationKeys.roomEpisodeDelete),
                      style: TextStyle(color: ctx.colors.error),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Progress of an episode being added (upload or server download).
class _TaskRow extends StatelessWidget {
  const _TaskRow({required this.task});

  final EpisodeTask task;

  @override
  Widget build(BuildContext context) {
    final p = task.progress;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr(TranslationKeys.roomEpisodeAdding).replaceAll('{title}', task.title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmall,
                ),
              ),
              if (p != null) Text('${(p * 100).round()}%', style: context.text.bodySmall),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: p, borderRadius: BorderRadius.circular(4)),
        ],
      ),
    );
  }
}
