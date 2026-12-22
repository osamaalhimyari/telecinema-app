import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/utils/episode_naming.dart';
import '/features/imdb/domain/entities/imdb_episode.dart';
import '/features/sources/data/datasources/sources_remote_datasource.dart';
import '/features/sources/domain/entities/link_source.dart';
import '/features/sources/presentation/widgets/source_picker.dart';
import '/features/topcinema/data/datasources/topcinema_remote_datasource.dart';
import '/features/topcinema/presentation/widgets/topcinema_picker_sheet.dart';
import '/injections/injection.dart';
import '/logic/localization/locale_cubit.dart';
import '/routes/routes_names.dart';
import '../bloc/detail/detail_cubit.dart';
import '../widgets/source_pick_actions.dart';
import '../widgets/source_picker_sheet.dart';

/// One episode of a series, opened from the episodes row on the title page:
/// its picture, name, rating, date and plot (all from IMDb), and one button
/// that gets THIS episode only — from the torrent search or from any of the
/// server's link sources — and makes a room for it.
///
/// Needs the title page's [DetailCubit] above it (the torrent search).
/// Opened from a room ([pickMode]) it pops with `{url, title}` instead.
class EpisodeDetailPage extends StatelessWidget {
  const EpisodeDetailPage({
    super.key,
    required this.seriesId,
    required this.seriesName,
    required this.episode,
    this.poster,
    this.year,
    this.pickMode = false,
  });

  /// The series' IMDb id (`tt…`).
  final String seriesId;
  final String seriesName;
  final ImdbEpisode episode;
  final String? poster;
  final String? year;
  final bool pickMode;

  /// `S1E1 (Pilot)`: the title the episode's video gets in a room.
  String get _title => episodeTitle(episode.season, episode.episode, episode.title);

  /// `Breaking Bad — S1E1 (Pilot)`: the room keeps the show as its name.
  String get _roomName => roomNameForEpisode(seriesName, _title);

  @override
  Widget build(BuildContext context) {
    final name = (episode.title ?? '').trim();
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 220,
            pinned: true,
            title: Text(seriesName, maxLines: 1, overflow: TextOverflow.ellipsis),
            flexibleSpace: FlexibleSpaceBar(background: _header(context)),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    episodeLabel(episode.season, episode.episode),
                    style: context.text.labelLarge?.copyWith(color: context.colors.primary, fontWeight: FontWeight.w700),
                  ),
                  if (name.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(name, style: context.text.headlineSmall),
                  ],
                  const SizedBox(height: 10),
                  _facts(context),
                  if ((episode.plot ?? '').isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(episode.plot!, style: context.text.bodyMedium),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          onPressed: () => _chooseSource(context),
          icon: Icon(pickMode ? Icons.add_rounded : Icons.play_arrow_rounded),
          label: Text(context.tr(pickMode ? TranslationKeys.episodeAdd : TranslationKeys.episodeWatch)),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final fallback = Container(
      color: context.colors.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(Icons.tv_rounded, size: 40, color: context.colors.onSurfaceVariant),
    );
    final url = episode.imageUrl ?? poster;
    if (url == null) return fallback;
    return Stack(
      fit: StackFit.expand,
      children: [
        CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          placeholder: (_, _) => Container(color: context.colors.surfaceContainerHighest),
          errorWidget: (_, _, _) => fallback,
        ),
        // Scrim so the pinned app-bar title and icons stay legible.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.45),
                Colors.transparent,
                context.colors.surface.withValues(alpha: 0.85),
              ],
              stops: const [0, 0.5, 1],
            ),
          ),
        ),
      ],
    );
  }

  /// Rating · date · running time, each only when IMDb has it.
  Widget _facts(BuildContext context) {
    final date = episode.airDate;
    final minutes = episode.runtimeSeconds == null ? null : (episode.runtimeSeconds! / 60).round();
    final upcoming = date != null && date.isAfter(DateTime.now());
    final muted = context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant);
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (episode.rating != null)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.star_rounded, size: 18, color: Colors.amber),
              const SizedBox(width: 4),
              Text(episode.rating!.toStringAsFixed(1), style: context.text.titleSmall),
              if (episode.votes != null) ...[
                const SizedBox(width: 4),
                Text('(${_votes(episode.votes!)})', style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant)),
              ],
            ],
          )
        else
          Text(context.tr(upcoming ? TranslationKeys.episodeNotAired : TranslationKeys.imdbNotRated), style: muted),
        if (date != null) Text(_date(date), style: muted),
        if (minutes != null && minutes > 0)
          Text(context.tr(TranslationKeys.episodeMinutes).replaceAll('{n}', '$minutes'), style: muted),
      ],
    );
  }

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _votes(int v) {
    if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(1)}M';
    if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}K';
    return '$v';
  }

  // ---- Getting the episode ------------------------------------------------

  /// The sources list (torrent + the server's link sources, in the admin's
  /// order); the picked one fetches this episode only.
  Future<void> _chooseSource(BuildContext context) async {
    final lang = context.read<LocaleCubit>().state.locale.languageCode;
    final sources = sl<SourcesRemoteDataSource>().list(series: true, lang: lang);
    final picked = await showModalBottomSheet<LinkSource>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: FutureBuilder<List<LinkSource>>(
          future: sources,
          builder: (context, snap) {
            // A video added to a room needs a direct link, not a torrent.
            final list = [
              for (final s in snap.data ?? const <LinkSource>[])
                if (!(s.isMagnet && pickMode)) s,
            ];
            // One torrent entry, however many magnet sources the admin listed.
            final seenMagnet = <bool>{};
            final shown = [for (final s in list) if (!s.isMagnet || seenMagnet.add(true)) s];
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(context.tr(TranslationKeys.episodeGetHow), style: context.text.titleMedium),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      '$seriesName  ›  $_title',
                      style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                    ),
                  ),
                  if (snap.connectionState != ConnectionState.done)
                    const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
                  else if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(context.tr(TranslationKeys.sourceNotFound), textAlign: TextAlign.center),
                    )
                  else
                    for (final s in shown)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.of(sheet).pop(s),
                          icon: Icon(s.iconData),
                          label: Text(s.label),
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                        ),
                      ),
                ],
              ),
            );
          },
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    if (picked.isMagnet) return _fromTorrent(context);
    if (picked.key == 'topcinema') return _fromTopcinema(context);
    return _fromSource(context, picked);
  }

  /// IMDb's name of this episode is already here: no look-up needed.
  Future<String?> _nameOf(int? season, int number) async =>
      number == episode.episode ? episode.title : null;

  Future<void> _fromTorrent(BuildContext context) async {
    final cubit = context.read<DetailCubit>();
    final search = cubit.resolveEpisode(seriesName: seriesName, season: episode.season, episode: episode.episode);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()),
      ),
    );
    final options = await search;
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    if (options.isEmpty) {
      context.showSnack(context.tr(TranslationKeys.torrentNotAvailable));
      return;
    }
    final chosen = await showEpisodeQualityDialog(context, episodeLabel: _roomName, options: options);
    if (chosen == null || !context.mounted) return;
    context.pushNamed(
      RoutesNames.createRoom,
      extra: {
        'name': _roomName,
        'magnet': chosen.magnet,
        'category': 'series',
        'imdbId': seriesId,
        'thumbnail': poster,
      },
    );
  }

  Future<void> _fromSource(BuildContext context, LinkSource src) async {
    final pick = await pickFromSource(
      context,
      source: src,
      datasource: sl<SourcesRemoteDataSource>(),
      title: seriesName,
      isSeries: true,
      year: year,
      imdbId: seriesId,
      season: episode.season,
      episode: episode.episode,
      episodeNameOf: _nameOf,
    );
    if (pick == null || !context.mounted) return;
    final added = await useSourcePick(
      context,
      pick,
      pickMode: pickMode,
      isSeries: true,
      imdbId: seriesId,
      poster: poster,
    );
    if (added != null && context.mounted) Navigator.of(context).pop(added);
  }

  Future<void> _fromTopcinema(BuildContext context) {
    final navigator = Navigator.of(context);
    return showTopcinemaPicker(
      context,
      title: seriesName,
      isSeries: true,
      datasource: sl<TopcinemaRemoteDataSource>(),
      category: 'series',
      imdbId: seriesId,
      poster: poster,
      year: year,
      season: episode.season,
      episode: episode.episode,
      episodeNameOf: _nameOf,
      onPicked: pickMode
          ? (url, roomName, epTitle) => navigator.pop(<String, String>{'url': url, 'title': epTitle ?? roomName})
          : null,
    );
  }
}
