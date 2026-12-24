import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '/core/errors/exceptions.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/utils/episode_naming.dart';
import '/injections/injection.dart';
import '/routes/routes_names.dart';
import '../../domain/entities/topcinema_candidate.dart';
import '../../data/datasources/topcinema_remote_datasource.dart';
import '../../data/topcinema_next_episode.dart';
import '../../domain/entities/topcinema_host.dart';
import '../../domain/entities/topcinema_source.dart';
import '../bloc/topcinema_seasons/topcinema_seasons_cubit.dart';
import '../bloc/topcinema_seasons/topcinema_seasons_state.dart';

/// Entry point for the ISOLATED topcinema "second way".
///
/// Flow: ask for an editable name (the url slug, prefilled from the title so the
/// user can correct it) → for a **series**, parse the site's seasons/episodes
/// and let the viewer drill in; for a **movie**, resolve directly → pick a
/// quality → create a `download` room from the direct link and open it.
///
/// Self-contained: it talks only to [TopcinemaRemoteDataSource] and navigates to
/// the room by slug. Nothing in the torrent/Cinemeta path is touched.
Future<void> showTopcinemaPicker(
  BuildContext context, {
  required String title,
  required bool isSeries,
  required TopcinemaRemoteDataSource datasource,
  String? category,
  String? imdbId,
  String? poster,

  /// The title's release year: tells apart titles with the same name
  /// (Dune 1984 / 2021). Without a sure match the user is asked which one.
  String? year,

  /// Go straight to this episode: the season and episode choices are skipped
  /// when the site lists that number; otherwise they are shown as usual.
  int? season,
  int? episode,

  /// IMDb's name of an episode, for the video's title (`S1E2 (Name)`).
  EpisodeNameLookup? episodeNameOf,

  /// When set, the picked link is handed to this instead of opening the
  /// Create Room screen. [episodeTitle] is the video's own title when an
  /// episode was picked.
  void Function(String url, String roomName, String? episodeTitle)? onPicked,
}) async {
  void done(_TopcinemaChoice choice) {
    // Remembered for "Add the next episode" in this show's rooms.
    if (isSeries && imdbId != null) {
      sl<TopcinemaNextEpisode>().remember(imdbId, name: choice.searchName ?? '', host: choice.host ?? '');
    }
    onPicked != null
        ? onPicked(choice.source.url, choice.roomName, choice.episodeTitle)
        : _openCreateRoom(context, choice, category, imdbId, poster);
  }

  // One field takes either the name or a pasted topcinema link (movie, episode
  // or series/season page) — only one is needed.
  final input = await _askName(context, _slugify(title));
  if (input == null || input.isEmpty || !context.mounted) return;

  final link = _asLink(input);
  if (link != null) {
    final choice = await _fromLink(context, datasource, link, title, episodeNameOf);
    if (choice != null && context.mounted) {
      done(choice);
    }
    return;
  }

  // The mirrors host the same catalogue behind the same scraper, but each has
  // titles the others are missing — so let the viewer pick which one to search
  // (pinned, no automatic failover) instead of the code always taking the first.
  final hosts = await _withLoading(context, datasource.hosts);
  if (hosts == null || !context.mounted) return;
  if (hosts.isEmpty) {
    context.showSnack(context.tr(TranslationKeys.topcinemaNotFound));
    return;
  }
  // Picking between one option is not a choice — skip straight through.
  final host = hosts.length == 1 ? hosts.first.url : await _pickHost(context, hosts);
  if (host == null || !context.mounted) return;

  final name = input;

  _TopcinemaChoice? choice;
  if (isSeries) {
    choice = await showModalBottomSheet<_TopcinemaChoice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SeasonsSheet(
        name: name,
        title: title,
        datasource: datasource,
        host: host,
        year: year,
        wantSeason: season,
        wantEpisode: episode,
        episodeNameOf: episodeNameOf,
      ),
    );
  } else {
    choice = await _pickMovie(context, datasource, name, title, host, year);
  }
  if (choice == null || !context.mounted) return;
  done(choice);
}

/// Hand off to the existing Create Room screen with the resolved link in the
/// download field, so the user can review the name / password / category
/// before creating. That screen owns the actual download + room creation.
void _openCreateRoom(
  BuildContext context,
  _TopcinemaChoice choice,
  String? category,
  String? imdbId,
  String? poster,
) {
  context.pushNamed(
    RoutesNames.createRoom,
    extra: {
      'name': choice.roomName,
      'videoUrl': choice.source.url,
      'category': category,
      'imdbId': imdbId,
      'thumbnail': poster,
    },
  );
}

/// Returns a normalized page url when [input] is a pasted link (with or
/// without `https://`), or null when it is a plain name. A trailing
/// `download/` or `watch/` segment is dropped so the page itself is resolved.
String? _asLink(String input) {
  var s = input.trim();
  final scheme = RegExp(r'^https?://', caseSensitive: false);
  final looksLikeUrl = scheme.hasMatch(s) || RegExp(r'^[\w-]+(\.[\w-]+)+/').hasMatch(s);
  if (!looksLikeUrl || s.contains(' ')) return null;
  if (!scheme.hasMatch(s)) s = 'https://$s';
  final uri = Uri.tryParse(s);
  if (uri == null || uri.host.isEmpty) return null;
  final segments = [...uri.pathSegments.where((x) => x.isNotEmpty)];
  while (segments.isNotEmpty && (segments.last == 'download' || segments.last == 'watch')) {
    segments.removeLast();
  }
  if (segments.isEmpty) return null;
  return Uri(scheme: 'https', host: uri.host, pathSegments: [...segments, '']).toString();
}

/// A pasted link: an episode or movie page resolves straight to its qualities;
/// a series/season page opens the seasons sheet on that page.
Future<_TopcinemaChoice?> _fromLink(
  BuildContext context,
  TopcinemaRemoteDataSource datasource,
  String link,
  String fallbackTitle,
  EpisodeNameLookup? episodeNameOf,
) async {
  String dec;
  try {
    dec = Uri.decodeFull(link);
  } catch (_) {
    dec = link;
  }
  final slug = RegExp(r'(?:مسلسل|فيلم|انمي)-(.+?)-(?:الموسم|الحلقة|مترجم)').firstMatch(dec)?.group(1);
  // The room is named after the title page it was opened from, not after the
  // site's page; the link's own name is only used when there is none.
  final linkTitle = fallbackTitle.trim().isNotEmpty || slug == null ? fallbackTitle : slug.replaceAll('-', ' ');

  final isEpisode = dec.contains('الحلقة');
  if (!isEpisode && dec.contains('/series/')) {
    return showModalBottomSheet<_TopcinemaChoice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SeasonsSheet(
        name: slug ?? linkTitle,
        title: linkTitle,
        datasource: datasource,
        startUrl: link,
        episodeNameOf: episodeNameOf,
      ),
    );
  }

  // Episode or movie page — the server resolves either the same way.
  // The episode's number comes from the link, its name from IMDb.
  final ep = isEpisode ? int.tryParse(RegExp(r'الحلقة-(\d+)').firstMatch(dec)?.group(1) ?? '') : null;
  final ord = RegExp(r'الموسم-(.+?)-').firstMatch(dec)?.group(1);
  final seasonIndex = ord == null ? -1 : _seasonOrdinals.indexOf(ord);
  final season = seasonIndex > 0 ? seasonIndex : null;
  String? epName;
  final sources = await _withLoading(context, () async {
    final name = ep == null ? null : episodeNameOf?.call(season, ep);
    final found = await datasource.resolveEpisode(link);
    epName = await name;
    return found;
  });
  if (sources == null || !context.mounted) return null;
  if (sources.isEmpty) {
    context.showSnack(context.tr(TranslationKeys.topcinemaNotFound));
    return null;
  }
  final epTitle = ep == null ? null : episodeTitle(season, ep, epName);
  final roomName = epTitle == null ? linkTitle : roomNameForEpisode(linkTitle, epTitle);
  final source = await _showQualityDialog(context, roomName, sources);
  return source == null
      ? null
      : _TopcinemaChoice(source, roomName, episodeTitle: epTitle, searchName: slug, host: Uri.tryParse(link)?.origin);
}

/// Arabic season ordinals as they appear in topcinema urls.
const _seasonOrdinals = [
  '', 'الاول', 'الثاني', 'الثالث', 'الرابع', 'الخامس',
  'السادس', 'السابع', 'الثامن', 'التاسع', 'العاشر',
];

/// The chosen source plus the room name to create (carries the episode label).
class _TopcinemaChoice {
  const _TopcinemaChoice(this.source, this.roomName, {this.episodeTitle, this.searchName, this.host});
  final TopcinemaSource source;
  final String roomName;

  /// `S1E2 (Name)` when an episode was picked: the video's own title.
  final String? episodeTitle;

  /// The name and mirror that found a series (remembered for the next episode).
  final String? searchName;
  final String? host;
}

String _pad(int n) => n.toString().padLeft(2, '0');

/// Title → url slug, e.g. `Widow's Bay` → `widows-bay`.
String _slugify(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r"['’`]"), '')
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');

/// Bottom sheet offering the [hosts] the server reports, returning the base url
/// of the one the viewer taps. Entries fall back to a generic, numbered
/// "Direct link N" (the site's identity is deliberately not shown) unless an
/// admin gave the mirror a name. The scraper is identical for every mirror —
/// this only pins which one it walks. Returns null if dismissed.
Future<String?> _pickHost(BuildContext context, List<TopcinemaHost> hosts) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Text(
              context.tr(TranslationKeys.topcinemaChooseSource),
              style: context.text.titleLarge,
            ),
          ),
          for (final (i, host) in hosts.indexed)
            ListTile(
              leading: const Icon(Icons.link_rounded),
              title: Text(
                host.label ?? '${context.tr(TranslationKeys.topcinemaDirectLink)} ${i + 1}',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(sheetContext).pop(host.url),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

/// Prompts for the (editable) name used to locate the title on topcinema.
Future<String?> _askName(BuildContext context, String initial) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(context.tr(TranslationKeys.topcinemaTitle)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr(TranslationKeys.topcinemaNameHint),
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
          child: Text(context.tr(TranslationKeys.topcinemaGo)),
        ),
      ],
    ),
  );
}

/// Movie path: resolve by name (with a blocking spinner), then pick a quality.
Future<_TopcinemaChoice?> _pickMovie(
  BuildContext context,
  TopcinemaRemoteDataSource datasource,
  String name,
  String title,
  String host,
  String? year,
) async {
  // Several films match and none for sure (Dune / Dune Part Two): ask.
  List<TopcinemaCandidate>? candidates;
  var sources = await _withLoading(context, () async {
    try {
      return await datasource.resolveMovie(name, host: host, year: year, choose: true);
    } on TopcinemaChoiceNeeded catch (e) {
      candidates = e.candidates;
      return const <TopcinemaSource>[];
    }
  });
  if (sources == null || !context.mounted) return null;
  final offered = candidates;
  if (offered != null && offered.isNotEmpty) {
    final picked = await showDialog<TopcinemaCandidate>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr(TranslationKeys.sourceWhichTitle)),
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [for (final c in offered) _candidateTile(c, () => Navigator.of(dialogContext).pop(c))],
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
    if (picked == null || !context.mounted) return null;
    sources = await _withLoading(context, () => datasource.resolveCandidate(picked));
    if (sources == null || !context.mounted) return null;
  }
  if (sources.isEmpty) {
    context.showSnack(context.tr(TranslationKeys.topcinemaNotFound));
    return null;
  }
  final source = await _showQualityDialog(context, title, sources);
  return source == null ? null : _TopcinemaChoice(source, title);
}

/// The show's own name in a page link (`breaking-bad`), for a later search.
String? _slugOf(String? url) {
  if (url == null) return null;
  String dec;
  try {
    dec = Uri.decodeFull(url);
  } catch (_) {
    dec = url;
  }
  return RegExp(r'(?:مسلسل|فيلم|انمي)-(.+?)-(?:الموسم|الحلقة|مترجم)').firstMatch(dec)?.group(1)?.replaceAll('-', ' ');
}

/// One of the titles the site offers when it is not sure which was meant.
Widget _candidateTile(TopcinemaCandidate c, VoidCallback onTap) => Card(
  margin: const EdgeInsets.only(bottom: 8),
  clipBehavior: Clip.antiAlias,
  child: ListTile(
    leading: Icon(c.isSeries ? Icons.tv_rounded : Icons.movie_outlined),
    title: Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis),
    onTap: onTap,
  ),
);

/// Runs [task] behind a modal spinner; surfaces a snack and returns null on
/// error.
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
  } on ServerException catch (e) {
    if (context.mounted) {
      Navigator.of(context).pop();
      context.showSnack(context.tr(e.message));
    }
    return null;
  } catch (_) {
    if (context.mounted) {
      Navigator.of(context).pop();
      context.showSnack(context.tr(TranslationKeys.topcinemaUnavailable));
    }
    return null;
  }
}

// ===========================================================================
// Series: seasons + episodes parsed from the site
// ===========================================================================

class _SeasonsSheet extends StatelessWidget {
  const _SeasonsSheet({
    required this.name,
    required this.title,
    required this.datasource,
    this.host,
    this.startUrl,
    this.year,
    this.wantSeason,
    this.wantEpisode,
    this.episodeNameOf,
  });

  final String? year;

  final String name;
  final String title;
  final TopcinemaRemoteDataSource datasource;
  final String? host;

  /// The episode to open straight away, when the site lists it.
  final int? wantSeason;
  final int? wantEpisode;
  final EpisodeNameLookup? episodeNameOf;

  /// A pasted series/season page to open instead of searching by [name].
  final String? startUrl;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) =>
          TopcinemaSeasonsCubit(
            title: title,
            name: name,
            datasource: datasource,
            host: host,
            startUrl: startUrl,
            year: year,
            wantSeason: wantSeason,
            wantEpisode: wantEpisode,
            episodeNameOf: episodeNameOf,
          ),
      child: _SeasonsView(title: title, episodeNameOf: episodeNameOf),
    );
  }
}

class _SeasonsView extends StatelessWidget {
  const _SeasonsView({required this.title, this.episodeNameOf});

  final String title;
  final EpisodeNameLookup? episodeNameOf;

  /// Final: a quality was chosen → return it so a download room is created.
  Future<void> _pickQuality(BuildContext context, TopcinemaSource source) async {
    final cubit = context.read<TopcinemaSeasonsCubit>();
    final state = cubit.state;
    final season = state.selectedSeason;
    final episode = state.selectedEpisode;
    final navigator = Navigator.of(context);
    // The video's title: its number and IMDb's name (asked for when the
    // episode was opened, so it is normally already here).
    final seasonNumber = (season?.number ?? 0) > 0 ? season!.number : null;
    final epTitle = episode == null
        ? null
        : episodeTitle(seasonNumber, episode.number, await episodeNameOf?.call(seasonNumber, episode.number));
    final roomName = epTitle == null ? title : roomNameForEpisode(title, epTitle);
    final startUrl = cubit.startUrl;
    if (!navigator.mounted) return;
    navigator.pop(
      _TopcinemaChoice(
        source,
        roomName,
        episodeTitle: epTitle,
        searchName: _slugOf(cubit.pickedUrl) ?? cubit.name,
        host: cubit.host ?? (startUrl == null ? null : Uri.tryParse(startUrl)?.origin),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.62,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      builder: (context, controller) {
        return BlocBuilder<TopcinemaSeasonsCubit, TopcinemaSeasonsState>(
          builder: (context, state) {
            final cubit = context.read<TopcinemaSeasonsCubit>();
            return ListView(
              controller: controller,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                Row(
                  children: [
                    if (cubit.canGoBack)
                      IconButton(
                        onPressed: state.loading ? null : cubit.back,
                        icon: const Icon(Icons.arrow_back_rounded),
                        visualDensity: VisualDensity.compact,
                      ),
                    Expanded(
                      child: Text(_heading(context, state), style: context.text.titleLarge),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: Text(
                    _subtitle(state),
                    style: context.text.bodyMedium?.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                ),
                ..._body(context, state),
              ],
            );
          },
        );
      },
    );
  }

  String _heading(BuildContext context, TopcinemaSeasonsState state) =>
      state.candidates.isNotEmpty ? context.tr(TranslationKeys.sourceWhichTitle) : _stepHeading(context, state);

  String _stepHeading(BuildContext context, TopcinemaSeasonsState state) => switch (state.step) {
    TopcinemaStep.seasons => context.tr(TranslationKeys.chooseSeason),
    TopcinemaStep.episodes => context.tr(TranslationKeys.chooseEpisode),
    TopcinemaStep.qualities => context.tr(TranslationKeys.chooseQuality),
  };

  /// Breadcrumb under the heading: title › season › episode.
  String _subtitle(TopcinemaSeasonsState state) {
    final parts = <String>[title];
    if (state.step != TopcinemaStep.seasons && state.selectedSeason != null) {
      parts.add(state.selectedSeason!.title);
    }
    if (state.step == TopcinemaStep.qualities && state.selectedEpisode != null) {
      parts.add(state.selectedEpisode!.title);
    }
    return parts.join('  ›  ');
  }

  List<Widget> _body(BuildContext context, TopcinemaSeasonsState state) {
    if (state.loading) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (state.errorKey != null) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 36),
          child: Center(child: Text(context.tr(state.errorKey!))),
        ),
      ];
    }
    if (state.candidates.isNotEmpty) {
      final cubit = context.read<TopcinemaSeasonsCubit>();
      return [for (final c in state.candidates) _candidateTile(c, () => cubit.pickCandidate(c))];
    }
    return switch (state.step) {
      TopcinemaStep.seasons => _seasonsView(context, state),
      TopcinemaStep.episodes => _episodesView(context, state),
      TopcinemaStep.qualities => _qualitiesView(context, state),
    };
  }

  List<Widget> _seasonsView(BuildContext context, TopcinemaSeasonsState state) {
    if (state.seasons.isEmpty) return _empty(context);
    final cubit = context.read<TopcinemaSeasonsCubit>();
    return [
      for (final s in state.seasons)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: const Icon(Icons.live_tv_rounded),
            title: Text('${context.tr(TranslationKeys.season)} ${s.number}'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => cubit.openSeason(s),
          ),
        ),
    ];
  }

  List<Widget> _episodesView(BuildContext context, TopcinemaSeasonsState state) {
    if (state.episodes.isEmpty) return _empty(context);
    final cubit = context.read<TopcinemaSeasonsCubit>();
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final e in state.episodes)
            _EpisodeButton(
              label: 'E${_pad(e.number)}',
              loading: false,
              onTap: () => cubit.openEpisode(e),
            ),
        ],
      ),
    ];
  }

  List<Widget> _qualitiesView(BuildContext context, TopcinemaSeasonsState state) {
    if (state.sources.isEmpty) return _empty(context);
    return [
      for (final s in state.sources) _qualityTile(context, s, () => _pickQuality(context, s)),
    ];
  }

  List<Widget> _empty(BuildContext context) => [
    Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Center(child: Text(context.tr(TranslationKeys.topcinemaNotFound))),
    ),
  ];
}

// ===========================================================================
// Shared: quality dialog + tiles
// ===========================================================================

Future<TopcinemaSource?> _showQualityDialog(
  BuildContext context,
  String heading,
  List<TopcinemaSource> sources,
) {
  return showDialog<TopcinemaSource>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(context.tr(TranslationKeys.chooseQuality)),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              heading,
              style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final s in sources)
                    _qualityTile(dialogContext, s, () => Navigator.of(dialogContext).pop(s)),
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

/// "Add the next episode": the name (editable) and the qualities in one
/// window. Returns the picked link and name, or null when closed.
Future<({String url, String title, String quality})?> showNextEpisodeDialog(
  BuildContext context, {
  required String title,
  required List<TopcinemaSource> sources,
}) {
  final name = TextEditingController(text: title);
  return showDialog<({String url, String title, String quality})>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(context.tr(TranslationKeys.chooseQuality)),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: name,
              maxLength: 120,
              decoration: InputDecoration(labelText: context.tr(TranslationKeys.roomEpisodeTitleHint)),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final s in sources)
                    _qualityTile(dialogContext, s, () {
                      final t = name.text.trim();
                      Navigator.of(dialogContext).pop((url: s.url, title: t.isEmpty ? title : t, quality: s.quality));
                    }),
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

Widget _qualityTile(BuildContext context, TopcinemaSource s, VoidCallback onTap) {
  return Card(
    margin: const EdgeInsets.only(bottom: 8),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      leading: Icon(Icons.movie_outlined, color: context.colors.primary),
      title: Text(s.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: s.meta.isEmpty ? null : Text(s.meta),
      trailing: const Icon(Icons.download_rounded),
      onTap: onTap,
    ),
  );
}

/// Compact `E01` button with a spinner while its sources resolve.
class _EpisodeButton extends StatelessWidget {
  const _EpisodeButton({required this.label, required this.loading, required this.onTap});

  final String label;
  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 72,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: loading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(
                label,
                style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
      ),
    );
  }
}
