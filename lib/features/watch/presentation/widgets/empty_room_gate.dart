import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '/core/utils/drive_link.dart';
import '/core/errors/exceptions.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/features/rooms/data/datasources/rooms_remote_datasource.dart';
import '/features/sources/data/datasources/sources_remote_datasource.dart';
import '/features/sources/domain/entities/link_source.dart';
import '/features/sources/presentation/widgets/source_picker.dart';
import '/injections/injection.dart';
import '/logic/localization/locale_cubit.dart';
import '/routes/routes_names.dart';
import '../../domain/entities/room_extras.dart' show RoomAction;
import '../bloc/watch_cubit.dart';

/// Stage of an `empty` room: "No video yet". The host gets "Add video"
/// (link / stream link / magnet, or a source when the room has a title);
/// everyone else waits. When the video is in, the server sends
/// `room_video_ready` and the page reloads (see WatchCubit).
class EmptyRoomGate extends StatefulWidget {
  const EmptyRoomGate({super.key});

  @override
  State<EmptyRoomGate> createState() => _EmptyRoomGateState();
}

class _EmptyRoomGateState extends State<EmptyRoomGate> {
  /// A download / torrent job is running: show its progress until the socket
  /// says the video is ready.
  String? _jobId;
  int? _percent;
  Timer? _poll;

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _watchJob(String jobId) {
    setState(() {
      _jobId = jobId;
      _percent = null;
    });
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) async {
      try {
        final p = await sl<RoomsRemoteDataSource>().downloadProgress(jobId);
        if (!mounted) return;
        if (p.isError) {
          _poll?.cancel();
          setState(() => _jobId = null);
          context.showSnack(context.tr(p.error ?? TranslationKeys.errorUnknown));
        } else {
          setState(() => _percent = p.percent);
        }
      } catch (_) {}
    });
  }

  void _addWithForm(BuildContext context) {
    final room = context.read<WatchCubit>().state.room;
    if (room == null) return;
    context.pushNamed(
      RoutesNames.createRoom,
      extra: {
        'name': room.name,
        'targetSlug': room.slug,
        'streamOnly': room.isStreamOnly,
        if (room.isStreamOnly) 'type': 'stream',
      },
    );
  }

  Future<void> _add(BuildContext context) async {
    final state = context.read<WatchCubit>().state;
    final room = state.room;
    if (room == null) return;
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AddVideoSheet(
        title: room.name,
        imdbId: room.imdbId,
        isSeries: room.category == 'series',
        streamOnly: room.isStreamOnly,
      ),
    );
    if (body == null || !context.mounted) return;
    try {
      final jobId = await sl<RoomsRemoteDataSource>().setSource(room.slug, body);
      if (!context.mounted) return;
      if (jobId != null) _watchJob(jobId);
      // Ready now: `room_video_ready` reloads the page.
    } on ServerException catch (e) {
      if (context.mounted) context.showSnack(context.tr(e.serverMessage ?? e.message));
    }
  }

  @override
  Widget build(BuildContext context) {
    // The creator, or a member allowed to add videos.
    final canAdd = context.select<WatchCubit, bool>((c) => c.state.can(RoomAction.add));
    final hasTitle = context.select<WatchCubit, bool>((c) => (c.state.room?.imdbId ?? '').isNotEmpty);
    const muted = TextStyle(color: Colors.white70);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.movie_creation_outlined, color: Colors.white54, size: 40),
            const SizedBox(height: 8),
            Text(context.tr(TranslationKeys.emptyRoomTitle), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            if (_jobId != null) ...[
              Text(
                _percent == null ? context.tr(TranslationKeys.downloadingVideo) : '${context.tr(TranslationKeys.downloadingVideo)} $_percent%',
                style: muted,
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: 180,
                child: LinearProgressIndicator(value: _percent == null ? null : _percent! / 100),
              ),
            ] else if (canAdd) ...[
              const SizedBox(height: 10),
              // The usual create-room source choice (torrent, link, stream,
              // YouTube, Telegram, file), adding to this room.
              FilledButton.icon(
                onPressed: () => _addWithForm(context),
                icon: const Icon(Icons.add_rounded),
                label: Text(context.tr(TranslationKeys.addVideo)),
              ),
              if (hasTitle) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => _add(context),
                  child: Text(context.tr(TranslationKeys.addVideoSources)),
                ),
              ],
            ] else
              Text(context.tr(TranslationKeys.emptyRoomWaiting), style: muted, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

enum _Kind { link, stream, magnet }

/// Host's "Add video" sheet. Pops the body for `POST /rooms/:slug/source`.
class _AddVideoSheet extends StatefulWidget {
  const _AddVideoSheet({required this.title, required this.isSeries, this.imdbId, this.streamOnly = false});

  final String title;
  final String? imdbId;
  final bool isSeries;

  /// Created as a stream room: only stream links, sources stream directly.
  final bool streamOnly;

  @override
  State<_AddVideoSheet> createState() => _AddVideoSheetState();
}

class _AddVideoSheetState extends State<_AddVideoSheet> {
  late _Kind _kind = widget.streamOnly ? _Kind.stream : _Kind.link;
  final _text = TextEditingController();
  Future<List<LinkSource>>? _sources;

  @override
  void initState() {
    super.initState();
    // Source buttons only for a room made from a title page.
    if ((widget.imdbId ?? '').isNotEmpty) {
      final lang = context.read<LocaleCubit>().state.locale.languageCode;
      _sources = sl<SourcesRemoteDataSource>().list(series: widget.isSeries, lang: lang);
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final t = _text.text.trim();
    final ok = switch (_kind) {
      _Kind.magnet => t.startsWith('magnet:'),
      _ => RegExp(r'^https?://', caseSensitive: false).hasMatch(t),
    };
    if (!ok) {
      context.showSnack(context.tr(_kind == _Kind.stream ? TranslationKeys.streamBadLink : TranslationKeys.needLink));
      return;
    }
    Navigator.of(context).pop(switch (_kind) {
      _Kind.link => {'roomType': 'download', 'videoUrl': directVideoUrl(t)},
      _Kind.stream => {'roomType': 'stream', 'videoUrl': directVideoUrl(t)},
      _Kind.magnet => {'roomType': 'torrent', 'magnet': t},
    });
  }

  Future<void> _fromSource(LinkSource src) async {
    final pick = await pickFromSource(
      context,
      source: src,
      datasource: sl<SourcesRemoteDataSource>(),
      title: widget.title,
      isSeries: widget.isSeries,
      imdbId: widget.imdbId,
    );
    if (pick == null || !mounted) return;
    final r = pick.result;
    if (widget.streamOnly && r.isMagnet) {
      context.showSnack(context.tr(TranslationKeys.roomStreamOnly));
      return;
    }
    final how = widget.streamOnly ? 'stream' : await askStreamOrDownload(context, r);
    if (how == null || !mounted) return;
    if (r.isMagnet) {
      Navigator.of(context).pop({'roomType': 'torrent', 'magnet': r.url});
    } else if (how == 'stream') {
      final ref = r.streamRef;
      Navigator.of(context).pop({
        'roomType': 'stream',
        'videoUrl': r.url,
        if (ref != null) 'streamSource': ref.source,
        if (ref != null) 'streamRef': ref.ref,
      });
    } else {
      Navigator.of(context).pop({'roomType': 'download', 'videoUrl': r.url});
    }
  }

  @override
  Widget build(BuildContext context) {
    final hint = switch (_kind) {
      _Kind.magnet => 'magnet:?xt=urn:btih:…',
      _ => context.tr(TranslationKeys.streamLinkHint),
    };
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(context.tr(TranslationKeys.addVideo), style: context.text.titleMedium),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final k in widget.streamOnly ? const [_Kind.stream] : _Kind.values)
                    ChoiceChip(
                      label: Text(context.tr(switch (k) {
                        _Kind.link => TranslationKeys.addVideoLink,
                        _Kind.stream => TranslationKeys.typeStream,
                        _Kind.magnet => TranslationKeys.addVideoMagnet,
                      })),
                      selected: _kind == k,
                      onSelected: (_) => setState(() => _kind = k),
                    ),
                ],
              ),
              if (_kind == _Kind.stream) ...[
                const SizedBox(height: 8),
                Text(context.tr(TranslationKeys.typeStreamDesc), style: context.text.bodySmall),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _text,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(hintText: hint, prefixIcon: const Icon(Icons.link_rounded)),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: _submit, child: Text(context.tr(TranslationKeys.add))),
              if (_sources != null)
                FutureBuilder<List<LinkSource>>(
                  future: _sources,
                  builder: (context, snap) {
                    final list = snap.data ?? const <LinkSource>[];
                    // Phone-side flows (torrent search, TopCinema) live on the
                    // title page; here only server-side sources.
                    final usable = list.where((s) => !s.isMagnet && s.key != 'topcinema').toList();
                    if (usable.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 16),
                        Text(context.tr(TranslationKeys.addVideoSources), style: context.text.labelLarge),
                        const SizedBox(height: 8),
                        for (final src in usable)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: OutlinedButton.icon(
                              onPressed: () => _fromSource(src),
                              icon: Icon(src.iconData),
                              label: Text(src.label),
                            ),
                          ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
