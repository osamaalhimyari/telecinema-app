import '/core/utils/size_label.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '/core/errors/exceptions.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/utils/episode_naming.dart';
import '/features/watch/domain/entities/episode_number.dart';
import '../../data/datasources/sources_remote_datasource.dart';
import '../../domain/entities/link_source.dart';
import '../../domain/entities/source_result.dart';

/// What the user picked from a source: a playable result and the room name
/// (the title; `Title — S1E2 (Name)` when an episode was chosen).
class SourcePick {
  const SourcePick(this.result, this.roomName, {this.episodeTitle});
  final SourceResult result;
  final String roomName;

  /// `S1E2 (Name)` when an episode was chosen: the video's own title.
  final String? episodeTitle;
}


/// The generic flow for any server-side link source (Admin → Sources):
/// editable name (or pasted page link) → mirror → seasons / episodes for
/// series → results, walking refs down until a playable link is picked.
/// Returns null when the user backs out or nothing was found (a snack says why).
Future<SourcePick?> pickFromSource(
  BuildContext context, {
  required LinkSource source,
  required SourcesRemoteDataSource datasource,
  required String title,
  required bool isSeries,
  String? year,
  String? imdbId,

  /// Go straight to this episode (the season and episode choices are skipped
  /// when the source has that number; otherwise they are asked as usual).
  int? season,
  int? episode,
  EpisodeNameLookup? episodeNameOf,
}) async {
  String name = title;
  String? link;
  if (source.askName) {
    final input = await _askName(context, source, _slugify(title));
    if (input == null || input.isEmpty || !context.mounted) return null;
    if (source.acceptsLink && RegExp(r'^https?://', caseSensitive: false).hasMatch(input)) {
      link = input;
    } else {
      name = input;
    }
  }
  String? site;
  if (link == null && source.sites.length > 1) {
    site = await _pickMirror(context, source);
    if (site == null || !context.mounted) return null;
  }
  final query = <String, dynamic>{
    'name': link != null ? title : name,
    'title': title,
    'year': year,
    'imdbId': imdbId,
    'type': isSeries ? 'series' : 'movie',
    'link': link,
    'site': site,
    'season': season,
    'episode': episode,
    // This app can show a "which one?" choice when the source is not sure.
    'choose': true,
  };

  if (source.hasEpisodes && (isSeries || link != null)) {
    return _episodesFlow(context, source, datasource, title, query, season, episode, episodeNameOf);
  }
  final list = await _withLoading(context, () => datasource.find(source.key, query));
  if (list == null || !context.mounted) return null;
  if (list.isEmpty) {
    context.showSnack(context.tr(TranslationKeys.sourceNotFound));
    return null;
  }
  if (list.length == 1 && list.first.isPlayable) return SourcePick(list.first, title);
  final r = await _chooseResult(context, source, datasource, title, list);
  return r == null ? null : SourcePick(r, title);
}

/// Playable (mp4 / hls) result: Stream (from the site) or Download (to the
/// server). Returns `stream`, `download`, or null when dismissed. A magnet
/// result needs no choice.
Future<String?> askStreamOrDownload(BuildContext context, SourceResult r) {
  if (r.isMagnet) return Future.value('download');
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.tr(TranslationKeys.streamOrDownload), style: context.text.titleMedium),
            const SizedBox(height: 4),
            Text(
              context.tr(TranslationKeys.streamOrDownloadHint),
              style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.public_rounded),
              title: Text(context.tr(TranslationKeys.streamAction)),
              onTap: () => Navigator.of(sheet).pop('stream'),
            ),
            ListTile(
              leading: const Icon(Icons.download_rounded),
              title: Text(context.tr(TranslationKeys.downloadAction)),
              onTap: () => Navigator.of(sheet).pop('download'),
            ),
          ],
        ),
      ),
    ),
  );
}

String _slugify(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r"['’`]"), '')
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');

String _pad(int n) => n.toString().padLeft(2, '0');

String errorText(BuildContext context, Object e) {
  if (e is ServerException) return context.tr(e.message);
  return context.tr(TranslationKeys.sourceUnavailable);
}

Future<String?> _askName(BuildContext context, LinkSource source, String initial) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(source.label),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr(source.acceptsLink ? TranslationKeys.sourceNameOrLinkHint : TranslationKeys.sourceNameHint),
            style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            autofocus: true,
            textInputAction: TextInputAction.go,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.edit_rounded)),
            onSubmitted: (v) => Navigator.of(dialogContext).pop(v.trim()),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(context.tr(TranslationKeys.cancel)),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim()),
          child: Text(context.tr(TranslationKeys.sourceFind)),
        ),
      ],
    ),
  );
}

Future<String?> _pickMirror(BuildContext context, LinkSource source) {
  return _choose<String>(
    context,
    context.tr(TranslationKeys.sourceChooseMirror),
    [
      for (var i = 0; i < source.sites.length; i++)
        (
          value: source.sites[i].url,
          title: source.sites[i].label ?? '${context.tr(TranslationKeys.sourceMirror)} ${i + 1}',
          subtitle: null,
          badge: null,
          rate: null,
        ),
    ],
  );
}

/// Runs [task] behind a modal spinner; a snack and null on error.
Future<T?> _withLoading<T>(BuildContext context, Future<T> Function() task) async {
  final future = task();
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    ),
  );
  try {
    final result = await future;
    if (context.mounted) Navigator.of(context).pop();
    return result;
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context).pop();
      context.showSnack(errorText(context, e));
    }
    return null;
  }
}

/// A simple list dialog; returns the picked value or null.
Future<T?> _choose<T>(
  BuildContext context,
  String heading,
  List<({T value, String title, String? subtitle, String? badge, int? rate})> items, {
  String? subheading,
}) {
  return showDialog<T>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(heading),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (subheading != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(subheading, style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant)),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final it in items)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        leading: it.badge == null
                            ? null
                            : Container(
                                width: 56,
                                height: 40,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: context.colors.primary.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  it.badge!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.text.labelSmall?.copyWith(color: context.colors.primary, fontWeight: FontWeight.w700),
                                ),
                              ),
                        title: Text(it.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: (it.subtitle == null || it.subtitle!.isEmpty) ? null : Text(it.subtitle!),
                        trailing: it.rate == null ? null : RateBadge(it.rate!),
                        onTap: () => Navigator.of(dialogContext).pop(it.value),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(context.tr(TranslationKeys.cancel)),
        ),
      ],
    ),
  );
}

/// Results → pick one; a result with only a ref is resolved and its results
/// shown next, until a playable one is picked.
Future<SourceResult?> _chooseResult(
  BuildContext context,
  LinkSource source,
  SourcesRemoteDataSource datasource,
  String heading,
  List<SourceResult> list,
) async {
  var current = list;
  while (context.mounted) {
    // Only pages to open (no link, no quality): the source found several
    // titles and is not sure which one was meant.
    final titles = current.every((r) => !r.isPlayable && (r.quality ?? '').isEmpty);
    final picked = await _choose<SourceResult>(
      context,
      context.tr(titles ? TranslationKeys.sourceWhichTitle : TranslationKeys.chooseQuality),
      [
        for (final r in current)
          (value: r, title: r.title, subtitle: r.meta, badge: r.isMagnet ? r.quality : null, rate: r.seeders),
      ],
      subheading: heading,
    );
    if (picked == null || !context.mounted) return null;
    if (picked.isPlayable) return picked;
    final next = await _withLoading(context, () => datasource.resolve(source.key, picked.ref));
    if (next == null || !context.mounted) return null;
    if (next.isEmpty) {
      context.showSnack(context.tr(TranslationKeys.sourceNotFound));
      continue;
    }
    if (next.length == 1 && next.first.isPlayable) return next.first;
    current = next;
  }
  return null;
}

Future<SourcePick?> _episodesFlow(
  BuildContext context,
  LinkSource source,
  SourcesRemoteDataSource datasource,
  String title,
  Map<String, dynamic> query,
  int? wantSeason,
  int? wantEpisode,
  EpisodeNameLookup? episodeNameOf,
) async {
  var first = await _withLoading(context, () => datasource.episodes(source.key, query));
  if (first == null || !context.mounted) return null;
  // Several shows match the name and none for sure: ask, never guess.
  if (first.candidates.isNotEmpty) {
    final picked = await _choose<SourceCandidate>(
      context,
      context.tr(TranslationKeys.sourceWhichTitle),
      [for (final c in first.candidates) (value: c, title: c.title, subtitle: null, badge: null, rate: null)],
      subheading: title,
    );
    if (picked == null || !context.mounted) return null;
    query = {...query, 'seasonRef': picked.ref};
    first = await _withLoading(context, () => datasource.episodes(source.key, query));
    if (first == null || !context.mounted) return null;
  }
  final direct = first.results;
  if (direct != null) {
    if (direct.isEmpty) {
      context.showSnack(context.tr(TranslationKeys.sourceNotFound));
      return null;
    }
    // A pasted link to one episode: the source names it `x — S01E02`; only
    // the number is taken from that.
    final number = EpisodeNumber.parse(first.name ?? '');
    final epTitle = number == null
        ? null
        : episodeTitle(number.season, number.episode, await episodeNameOf?.call(number.season, number.episode));
    if (!context.mounted) return null;
    final name = epTitle == null ? title : roomNameForEpisode(title, epTitle);
    final r = await _chooseResult(context, source, datasource, name, direct);
    return r == null ? null : SourcePick(r, name, episodeTitle: epTitle);
  }
  if (first.seasons.isEmpty && first.episodes.isEmpty) {
    context.showSnack(context.tr(TranslationKeys.sourceNotFound));
    return null;
  }

  while (context.mounted) {
    if (!context.mounted) return null;
    // Season (only asked when there are several).
    SourceSeason? season;
    if (first.seasons.length > 1) {
      season = wantSeason == null ? null : first.seasons.where((s) => s.number == wantSeason).firstOrNull;
      if (season == null) {
        season = await _choose<SourceSeason>(
          context,
          context.tr(TranslationKeys.season),
          [for (final s in first.seasons) (value: s, title: s.title.isNotEmpty ? s.title : '${context.tr(TranslationKeys.season)} ${s.number}', subtitle: null, badge: 'S${_pad(s.number)}', rate: null)],
          subheading: title,
        );
        if (season == null || !context.mounted) return null;
      }
    } else {
      season = first.seasons.isNotEmpty ? first.seasons.first : null;
    }

    List<SourceEpisode> episodes;
    if (season?.episodes != null) {
      episodes = season!.episodes!;
    } else if (season != null && season.number != first.season && season.ref != null) {
      final d = await _withLoading(context, () => datasource.episodes(source.key, {...query, 'seasonRef': season!.ref}));
      if (d == null || !context.mounted) return null;
      episodes = d.episodes;
    } else {
      episodes = first.episodes;
    }
    if (!context.mounted) return null;
    if (episodes.isEmpty) {
      context.showSnack(context.tr(TranslationKeys.sourceNotFound));
      if (first.seasons.length > 1) continue;
      return null;
    }

    // Straight to the wanted episode, when this is its season and it is listed.
    final listed = season?.number ?? first.season ?? 0;
    final rightSeason = wantSeason == null || listed == wantSeason || (listed == 0 && wantSeason == 1);
    final wanted = wantEpisode == null || !rightSeason ? null : episodes.where((e) => e.number == wantEpisode).firstOrNull;
    // Asked only once: after a miss the choices are shown as usual.
    wantSeason = null;
    wantEpisode = null;
    var picked = wanted;
    picked ??= await _choose<SourceEpisode>(
      context,
      context.tr(TranslationKeys.chooseEpisode),
      [for (final e in episodes) (value: e, title: e.title.isNotEmpty ? e.title : 'E${_pad(e.number)}', subtitle: null, badge: 'E${_pad(e.number)}', rate: null)],
      subheading: season == null ? title : '$title  ›  ${season.title.isNotEmpty ? season.title : 'S${_pad(season.number)}'}',
    );
    if (picked == null || !context.mounted) {
      if (first.seasons.length > 1 && context.mounted) continue;
      return null;
    }
    final episode = picked;
    final seasonNumber = (season?.number ?? 0) > 0 ? season!.number : null;
    // IMDb's name for the episode is looked up in the same wait.
    String? epName;
    final results = await _withLoading(context, () async {
      final name = episodeNameOf?.call(seasonNumber, episode.number);
      final found = await datasource.resolve(source.key, episode.ref);
      epName = await name;
      return found;
    });
    // The video's title: its number and IMDb's name, e.g. `S1E2 (Name)`.
    final epTitle = episodeTitle(seasonNumber, episode.number, epName);
    final roomName = roomNameForEpisode(title, epTitle);
    if (results == null || !context.mounted) return null;
    if (results.isEmpty) {
      context.showSnack(context.tr(TranslationKeys.sourceNotFound));
      continue;
    }
    final r = await _chooseResult(context, source, datasource, roomName, results);
    if (r != null) return SourcePick(r, roomName, episodeTitle: epTitle);
    return null;
  }
  return null;
}
