import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/shared/status_view.dart';
import '/features/imdb/data/imdb_episode_names.dart';
import '/features/imdb/domain/entities/imdb_episode.dart';
import '/features/imdb/presentation/widgets/imdb_ratings_section.dart';
import '/features/imdb/presentation/widgets/imdb_similar_section.dart';
import '/features/releases/presentation/bloc/releases_cubit.dart';
import '/features/sources/data/datasources/sources_remote_datasource.dart';
import '/features/sources/domain/entities/link_source.dart';
import '/features/sources/presentation/widgets/source_picker.dart';
import '/features/topcinema/data/datasources/topcinema_remote_datasource.dart';
import '/features/topcinema/presentation/widgets/topcinema_picker_sheet.dart';
import '/injections/injection.dart';
import '/logic/localization/locale_cubit.dart';
import '/routes/routes_names.dart';
import '../../domain/entities/catalog_item.dart';
import '../../domain/entities/meta_detail.dart';
import '../bloc/detail/detail_cubit.dart';
import '../bloc/detail/detail_state.dart';
import '../widgets/source_pick_actions.dart';
import 'episode_detail_page.dart';
import '../widgets/source_picker_sheet.dart';

/// Full title page: background, poster, metadata and description, with a sticky
/// Create Room button that appears once a torrent has been found.
class DetailPage extends StatelessWidget {
  const DetailPage({
    super.key,
    required this.type,
    required this.id,
    this.initial,
    this.pickMode = false,
  });

  final String type;
  final String id;

  /// Opened from a room ("add a video from the show page"): choosing a link
  /// pops this page with `{url, title}` instead of creating a room.
  final bool pickMode;

  /// Optional catalogue item passed via `extra` so the header can render
  /// instantly while the full metadata loads.
  final CatalogItem? initial;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<DetailCubit>(
      create: (_) => sl<DetailCubit>()
        ..load(type: type, id: id, title: initial?.name ?? '', tryOtherType: pickMode),
      child: _DetailView(id: id, initial: initial, pickMode: pickMode),
    );
  }
}

class _DetailView extends StatelessWidget {
  const _DetailView({required this.id, this.initial, this.pickMode = false});

  final bool pickMode;

  /// IMDB id of this title (the route param) — carried into the created room so
  /// it can later search subtitles by IMDB id.
  final String id;
  final CatalogItem? initial;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: BlocBuilder<DetailCubit, DetailState>(
        builder: (context, state) {
          if (state.status == DetailStatus.failure && initial == null) {
            return SafeArea(
              child: StatusView(
                icon: Icons.cloud_off_rounded,
                title: context.tr(TranslationKeys.errorUnknown),
                message: context.tr(state.errorKey ?? TranslationKeys.errorUnknown),
                actionLabel: context.tr(TranslationKeys.retry),
                onAction: () {},
              ),
            );
          }
          return _content(context, state);
        },
      ),
      bottomNavigationBar: BlocBuilder<DetailCubit, DetailState>(
        builder: (context, state) => _bottomBar(context, state),
      ),
    );
  }

  Widget _content(BuildContext context, DetailState state) {
    final detail = state.detail;
    final poster = detail?.poster ?? initial?.poster;
    final background = detail?.background ?? poster;
    final name = detail?.name ?? initial?.name ?? '';
    final year = detail?.releaseInfo ?? initial?.releaseInfo;
    final rating = detail?.imdbRating ?? initial?.imdbRating;
    final genres = detail?.genres ?? initial?.genres ?? const <String>[];

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          expandedHeight: 240,
          pinned: true,
          actions: [
            // Release alerts for this title: on / off (kept on the server).
            if (_looksLikeImdbId(id)) _ReleaseToggle(mediaId: id),
            // A room with no video yet: the host adds the video inside it.
            if (!pickMode) Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: FilledButton.tonalIcon(
                onPressed: name.isEmpty ? null : () => _createEmpty(context, state),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(context.tr(TranslationKeys.useTitle)),
                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
              ),
            ),
          ],
          flexibleSpace: FlexibleSpaceBar(
            background: _header(context, background),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _posterThumb(context, poster),
                const SizedBox(width: 16),
                Expanded(
                  child: _titleBlock(context, name, year, rating, detail),
                ),
              ],
            ),
          ),
        ),
        if (genres.isNotEmpty)
          SliverToBoxAdapter(child: _genres(context, genres)),
        if (detail?.description != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(detail!.description!, style: context.text.bodyMedium),
            ),
          ),
        if (state.status == DetailStatus.loading)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
        // IMDb season/episode ratings dashboard — series only, and only when we
        // have a real IMDB id to scrape. Self-collapsing (renders nothing while
        // it loads or if IMDb has no episode data), so it's safe to always add.
        if (state.isSeries && _looksLikeImdbId(id))
          SliverToBoxAdapter(
            child: ImdbRatingsSection(imdbId: id, onEpisodeTap: (e) => _openEpisode(context, state, e)),
          ),
        // Cast (tap to filter by actor) and similar titles, from IMDb. Renders
        // nothing while it loads or when IMDb has neither.
        if (_looksLikeImdbId(id))
          SliverToBoxAdapter(
            child: ImdbSimilarSection(
              imdbId: id,
              isSeries: state.isSeries,
              onOpen: (t) async {
                // Opened from a room: the similar title's page hands its
                // picked link back through this one.
                final picked = await context.pushNamed<Object?>(
                  RoutesNames.browseDetail,
                  pathParameters: {'type': t.isSeries ? 'series' : 'movie', 'id': t.id},
                  queryParameters: {if (pickMode) 'pick': '1'},
                );
                if (pickMode && picked != null && context.mounted) context.pop(picked);
              },
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }

  Widget _header(BuildContext context, String? url) {
    final fallback = Container(color: context.colors.surfaceContainerHighest);
    if (url == null) return fallback;
    return Stack(
      fit: StackFit.expand,
      children: [
        CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          placeholder: (_, _) => fallback,
          errorWidget: (_, _, _) => fallback,
        ),
        // Scrim so the pinned app-bar icons stay legible over bright art.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.35),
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

  Widget _posterThumb(BuildContext context, String? url) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 104,
        height: 156,
        child: url == null
            ? Container(color: context.colors.surfaceContainerHighest)
            : CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                placeholder: (_, _) =>
                    Container(color: context.colors.surfaceContainerHighest),
                errorWidget: (_, _, _) =>
                    Container(color: context.colors.surfaceContainerHighest),
              ),
      ),
    );
  }

  Widget _titleBlock(
    BuildContext context,
    String name,
    String? year,
    String? rating,
    MetaDetail? detail,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: context.text.headlineSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (rating != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.star_rounded, size: 16, color: Colors.amber),
                  const SizedBox(width: 4),
                  Text(rating, style: context.text.titleSmall),
                ],
              ),
            if (year != null) Text(year, style: context.text.bodyMedium),
            if (detail?.runtime != null)
              Text(detail!.runtime!, style: context.text.bodyMedium),
          ],
        ),
      ],
    );
  }

  Widget _genres(BuildContext context, List<String> genres) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final g in genres)
            Chip(
              label: Text(g),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }

  Widget _bottomBar(BuildContext context, DetailState state) {
    final searching = state.torrentStatus == TorrentStatus.searching;
    // A series can be opened as soon as Cinemeta knows its episodes — even when
    // the IMDB-id torrent search found only packs (each episode resolves on
    // tap). Movies need an actual torrent result.
    final hasEpisodes = state.isSeries && (state.detail?.episodes.isNotEmpty ?? false);
    final canPick = !searching && (state.hasSources || hasEpisodes);

    final label = searching
        ? context.tr(TranslationKeys.torrentSearching)
        : canPick
            ? context.tr(
                state.isSeries
                    ? TranslationKeys.chooseEpisode
                    : TranslationKeys.chooseQuality,
              )
            : context.tr(TranslationKeys.torrentNotAvailable);

    // [before] runs first (closes the sources sheet when shown inside it).
    Widget torrentButton([VoidCallback? before]) => FilledButton.icon(
      onPressed: canPick
          ? () {
              before?.call();
              _openPicker(context, state);
            }
          : null,
      icon: searching
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(canPick ? Icons.playlist_play_rounded : Icons.block_rounded),
      label: Text(label),
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
      ),
    );

    // One button per link source from Admin → Sources, in the admin's order.
    // The magnet source is the torrent button (the phone's own search) and
    // TopCinema has its own picker (searches from the phone or the server, see
    // Settings); the rest run on the server through the generic picker.
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: _SourceButtons(
        isSeries: state.isSeries,
        torrentButton: torrentButton,
        // A video added to a room needs a direct link, not a torrent.
        linksOnly: pickMode,
        onTap: (src) => _openSource(context, state, src),
      ),
    );
  }

  /// A server-side source (Admin → Sources): generic picker → Stream or
  /// Download → the Create Room screen, pre-filled.
  Future<void> _openSource(BuildContext context, DetailState state, LinkSource src) async {
    final name = state.detail?.name ?? initial?.name ?? '';
    if (name.isEmpty) return;
    if (src.key == 'topcinema') return _openTopcinema(context, state);
    final pick = await pickFromSource(
      context,
      source: src,
      datasource: sl<SourcesRemoteDataSource>(),
      title: name,
      isSeries: state.isSeries,
      year: _year(state),
      imdbId: _looksLikeImdbId(id) ? id : null,
      episodeNameOf: _episodeName,
    );
    if (pick == null || !context.mounted) return;
    final added = await useSourcePick(
      context,
      pick,
      pickMode: pickMode,
      isSeries: state.isSeries,
      imdbId: _looksLikeImdbId(id) ? id : null,
      poster: state.detail?.poster ?? initial?.poster,
    );
    if (added != null && context.mounted) context.pop(added);
  }

  /// IMDb's name of an episode of this title, for the video's title.
  Future<String?> _episodeName(int? season, int episode) =>
      sl<ImdbEpisodeNames>().nameOf(_looksLikeImdbId(id) ? id : null, season, episode);

  String? _year(DetailState state) =>
      RegExp(r'\d{4}').firstMatch(state.detail?.releaseInfo ?? initial?.releaseInfo ?? '')?.group(0);

  /// An episode card was tapped: its own page, where that episode alone can
  /// be fetched. Opened from a room, the picked link is handed back to it.
  Future<void> _openEpisode(BuildContext context, DetailState state, ImdbEpisode episode) async {
    final name = state.detail?.name ?? initial?.name ?? '';
    if (name.isEmpty) return;
    final cubit = context.read<DetailCubit>();
    final picked = await Navigator.of(context).push<Map<String, String>>(
      MaterialPageRoute(
        builder: (_) => BlocProvider.value(
          value: cubit,
          child: EpisodeDetailPage(
            seriesId: id,
            seriesName: name,
            episode: episode,
            poster: state.detail?.poster ?? initial?.poster,
            year: _year(state),
            pickMode: pickMode,
          ),
        ),
      ),
    );
    if (picked != null && context.mounted) context.pop(picked);
  }

  /// "Create room" without a video: the Create Room screen in its empty mode.
  void _createEmpty(BuildContext context, DetailState state) {
    context.pushNamed(
      RoutesNames.createRoom,
      extra: {
        'type': 'empty',
        'name': state.detail?.name ?? initial?.name ?? '',
        'category': state.isSeries ? 'series' : 'movies',
        'imdbId': _looksLikeImdbId(id) ? id : null,
        'thumbnail': state.detail?.poster ?? initial?.poster,
      },
    );
  }

  /// Opens the standalone topcinema picker — completely separate from the
  /// torrent flow above. Resolves a direct CDN link and creates a download room.
  void _openTopcinema(BuildContext context, DetailState state) {
    final name = state.detail?.name ?? initial?.name ?? '';
    if (name.isEmpty) return;
    showTopcinemaPicker(
      context,
      title: name,
      isSeries: state.isSeries,
      datasource: sl<TopcinemaRemoteDataSource>(),
      category: state.isSeries ? 'series' : 'movies',
      imdbId: id,
      poster: state.detail?.poster ?? initial?.poster,
      year: _year(state),
      episodeNameOf: _episodeName,
      onPicked: pickMode
          ? (url, roomName, epTitle) => context.pop(<String, String>{'url': url, 'title': epTitle ?? roomName})
          : null,
    );
  }

  /// True for a real IMDB id (`tt` + digits) — Cinemeta catalogue ids are IMDB
  /// ids, but this guards against any other id scheme sneaking into the route.
  static bool _looksLikeImdbId(String id) => RegExp(r'^tt\d+$').hasMatch(id);

  void _openPicker(BuildContext context, DetailState state) {
    final name = state.detail?.name ?? initial?.name ?? '';
    final poster = state.detail?.poster ?? initial?.poster;
    final cubit = context.read<DetailCubit>();
    showSourcePicker(
      context,
      title: name,
      isSeries: state.isSeries,
      torrents: state.torrents,
      episodes: state.detail?.episodes ?? const [],
      onResolveEpisode: (season, episode) =>
          cubit.resolveEpisode(seriesName: name, season: season, episode: episode),
      episodeNameOf: _episodeName,
      onSelected: (magnet, roomName) {
        context.pushNamed(
          RoutesNames.createRoom,
          extra: {
            'name': roomName,
            'magnet': magnet,
            'category': state.isSeries ? 'series' : 'movies',
            'imdbId': id,
            'thumbnail': poster,
          },
        );
      },
    );
  }
}

/// The title's source buttons: every active source from `GET /api/sources`,
/// in the admin's order. A magnet source shows as [torrentButton]; until the
/// list arrives only the torrent button is shown. Loaded once per page.
class _SourceButtons extends StatefulWidget {
  const _SourceButtons({
    required this.isSeries,
    required this.torrentButton,
    required this.onTap,
    this.linksOnly = false,
  });

  final bool isSeries;

  /// Only sources that give a direct link (no torrent button).
  final bool linksOnly;

  /// Builds the torrent button; its argument runs before the button's action.
  final Widget Function([VoidCallback? before]) torrentButton;
  final void Function(LinkSource source) onTap;

  @override
  State<_SourceButtons> createState() => _SourceButtonsState();
}

class _SourceButtonsState extends State<_SourceButtons> {
  Future<List<LinkSource>>? _future;
  bool? _forSeries;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void didUpdateWidget(covariant _SourceButtons old) {
    super.didUpdateWidget(old);
    _load();
  }

  void _load() {
    if (_future != null && _forSeries == widget.isSeries) return;
    _forSeries = widget.isSeries;
    final lang = context.read<LocaleCubit>().state.locale.languageCode;
    _future = sl<SourcesRemoteDataSource>().list(series: widget.isSeries, lang: lang);
  }

  /// One button per source, in the admin's order. [before] runs before each
  /// button's action.
  List<Widget> _buttons(List<LinkSource> list, [VoidCallback? before]) {
    final children = <Widget>[];
    var torrentShown = false;
    for (final src in list) {
      if (src.isMagnet) {
        if (torrentShown || widget.linksOnly) continue;
        torrentShown = true;
        children.add(widget.torrentButton(before));
      } else {
        children.add(
          OutlinedButton.icon(
            onPressed: () {
              before?.call();
              widget.onTap(src);
            },
            icon: Icon(src.iconData),
            label: Text(src.label),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          ),
        );
      }
    }
    return children;
  }

  void _showAll(BuildContext context, List<LinkSource> list) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final b in _buttons(list, () => Navigator.of(sheet).pop())) Padding(padding: const EdgeInsets.only(bottom: 8), child: b),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<LinkSource>>(
      future: _future,
      builder: (context, snap) {
        // Loading, or the list failed: keep the phone's torrent search usable.
        if (!snap.hasData) {
          return widget.linksOnly ? const LinearProgressIndicator() : widget.torrentButton();
        }
        final list = snap.data ?? const <LinkSource>[];
        final direct = _buttons(list);
        if (direct.isEmpty) return const SizedBox.shrink();
        if (direct.length == 1) return direct.first;
        // Several sources: one button that opens the list.
        return FilledButton.icon(
          onPressed: () => _showAll(context, list),
          icon: const Icon(Icons.playlist_play_rounded),
          label: Text(context.tr(TranslationKeys.chooseSource)),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        );
      },
    );
  }
}

/// App-bar bell: turns this title's release alerts off / on.
class _ReleaseToggle extends StatelessWidget {
  const _ReleaseToggle({required this.mediaId});

  final String mediaId;

  @override
  Widget build(BuildContext context) {
    final muted = context.select<ReleasesCubit, bool>((c) => c.state.isMuted(mediaId));
    return IconButton(
      tooltip: context.tr(muted ? TranslationKeys.releasesTurnOn : TranslationKeys.releasesTurnOff),
      icon: Icon(muted ? Icons.notifications_off_outlined : Icons.notifications_active_outlined),
      onPressed: () async {
        final ok = await context.read<ReleasesCubit>().setMuted(mediaId, !muted);
        if (!context.mounted) return;
        context.showSnack(
          context.tr(!ok ? TranslationKeys.errorUnknown : (muted ? TranslationKeys.releasesOn : TranslationKeys.releasesOff)),
        );
      },
    );
  }
}
