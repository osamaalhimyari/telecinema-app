import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/shared/status_view.dart';
import '/features/cinema/domain/entities/cinema_item.dart';
import '/features/groups/presentation/bloc/groups_cubit.dart';
import '/routes/routes_names.dart';
import '../../../browse/domain/entities/catalog_item.dart';
import '../../../browse/presentation/widgets/browse_shimmer.dart';
import '../../../browse/presentation/widgets/poster_card.dart';
import '../bloc/catalog_favorites_cubit.dart';
import '../bloc/catalog_favorites_state.dart';
import '../bloc/favorites_filter/favorites_filter_cubit.dart';
import '../bloc/favorites_filter/favorites_filter_state.dart';

/// Poster grid of saved titles: every group's when [groupId] is null (the
/// Favorites tab — each poster shows the group names it is saved in), or one
/// group's (the group page's Favorites tab). Opens the right detail page per
/// title (IMDB/Browse vs Cinema). A source filter appears when both
/// catalogues are present.
class FavoritesGrid extends StatelessWidget {
  const FavoritesGrid({super.key, this.groupId});

  final int? groupId;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => FavoritesFilterCubit(),
      child: _FavoritesGridView(groupId: groupId),
    );
  }
}

class _FavoritesGridView extends StatelessWidget {
  const _FavoritesGridView({this.groupId});

  final int? groupId;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CatalogFavoritesCubit, CatalogFavoritesState>(
      builder: (context, state) {
        final items = groupId == null ? state.items : state.itemsInGroup(groupId!);
        // Only show the shimmer on the very first load — a pull-to-refresh
        // keeps the current grid visible behind the refresh spinner.
        return switch (state.status) {
          CatalogFavoritesStatus.initial => const BrowseShimmer(),
          CatalogFavoritesStatus.loading when items.isEmpty => const BrowseShimmer(),
          CatalogFavoritesStatus.failure when items.isEmpty => StatusView(
            icon: Icons.cloud_off_rounded,
            title: context.tr(TranslationKeys.errorUnknown),
            message: context.tr(state.errorKey ?? TranslationKeys.errorUnknown),
            actionLabel: context.tr(TranslationKeys.retry),
            onAction: () => context.read<CatalogFavoritesCubit>().load(),
          ),
          _ => _body(context, state, items),
        };
      },
    );
  }

  Widget _body(BuildContext context, CatalogFavoritesState state, List<CatalogItem> all) {
    if (all.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => context.read<CatalogFavoritesCubit>().load(),
        child: ListView(
          children: [
            SizedBox(height: MediaQuery.sizeOf(context).height * 0.12),
            StatusView(
              icon: Icons.favorite_border_rounded,
              title: context.tr(TranslationKeys.favoritesEmpty),
              message: context.tr(TranslationKeys.favoritesEmptyHint),
            ),
          ],
        ),
      );
    }

    final hasEgybest = all.any((i) => i.isEgybest);
    final hasCinemeta = all.any((i) => !i.isEgybest);
    final showFilter = hasEgybest && hasCinemeta;
    final showGroups = groupId == null;
    final groups = context.watch<GroupsCubit>().state;

    return BlocBuilder<FavoritesFilterCubit, FavoritesFilterState>(
      builder: (context, filter) {
        final items = filter.source == null
            ? all
            : all.where((i) => i.source == filter.source).toList();

        return Column(
          children: [
            if (showFilter) _filter(context, filter.source),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => context.read<CatalogFavoritesCubit>().load(),
                child: GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 180,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 14,
                    childAspectRatio: showGroups ? 0.52 : 0.58,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final item = items[i];
                    final card = PosterCard(item: item, onTap: () => _openDetail(context, item));
                    if (!showGroups) return card;
                    final names = [
                      for (final id in state.groupIdsOf(item.id)) groups.byId(id)?.name,
                    ].whereType<String>().join(' · ');
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: card),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(Icons.groups_2_outlined, size: 13, color: context.colors.outline),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                names,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.labelSmall?.copyWith(color: context.colors.outline),
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _filter(BuildContext context, String? source) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: SizedBox(
        width: double.infinity,
        child: SegmentedButton<String?>(
          segments: [
            ButtonSegment(value: null, label: Text(context.tr(TranslationKeys.categoryAll))),
            ButtonSegment(
              value: 'cinemeta',
              label: Text(context.tr(TranslationKeys.favoritesSourceImdb)),
            ),
            ButtonSegment(
              value: 'egybest',
              label: Text(context.tr(TranslationKeys.favoritesSourceCinema)),
            ),
          ],
          selected: {source},
          onSelectionChanged: (s) => context.read<FavoritesFilterCubit>().select(s.first),
          showSelectedIcon: false,
        ),
      ),
    );
  }

  /// EgyBest favorites open the Cinema detail page; everything else (legacy +
  /// Cinemeta) opens the Browse/IMDB detail page.
  void _openDetail(BuildContext context, CatalogItem item) {
    if (item.isEgybest) {
      context.pushNamed(
        RoutesNames.cinemaDetail,
        pathParameters: {'type': item.type, 'id': item.id},
        extra: CinemaItem.fromCatalogItem(item),
      );
    } else {
      context.pushNamed(
        RoutesNames.browseDetail,
        pathParameters: {'type': item.type, 'id': item.id},
        extra: item,
      );
    }
  }
}
