import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/shared/status_view.dart';
import '/features/browse/presentation/widgets/browse_shimmer.dart';
import '/features/browse/presentation/widgets/poster_card.dart';
import '/injections/injection.dart';
import '/routes/routes_names.dart';
import '../bloc/recent_releases_cubit.dart';
import '../bloc/recent_releases_state.dart';

/// Recently released movies and series (Cinemeta), newest first. Opened from
/// the Browse tab's app bar; each card opens the IMDB detail page.
class RecentReleasesPage extends StatelessWidget {
  const RecentReleasesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<RecentReleasesCubit>(
      create: (_) => sl<RecentReleasesCubit>()..load(),
      child: Scaffold(
        appBar: AppBar(title: Text(context.tr(TranslationKeys.recentReleases))),
        body: BlocBuilder<RecentReleasesCubit, RecentReleasesState>(
          builder: (context, state) => switch (state.status) {
            RecentReleasesStatus.loading => const BrowseShimmer(),
            RecentReleasesStatus.failure => StatusView(
              icon: Icons.cloud_off_rounded,
              title: context.tr(TranslationKeys.errorUnknown),
              message: context.tr(state.errorKey ?? TranslationKeys.errorUnknown),
              actionLabel: context.tr(TranslationKeys.retry),
              onAction: () => context.read<RecentReleasesCubit>().load(),
            ),
            RecentReleasesStatus.success => _grid(context, state),
          },
        ),
      ),
    );
  }

  Widget _grid(BuildContext context, RecentReleasesState state) {
    final items = state.visibleItems;
    if (items.isEmpty && !state.hasMore) {
      return StatusView(
        icon: Icons.new_releases_outlined,
        title: context.tr(TranslationKeys.recentReleasesEmpty),
      );
    }
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 180,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              childAspectRatio: 0.58,
            ),
            itemCount: items.length,
            itemBuilder: (context, i) {
              final item = items[i];
              return PosterCard(
                item: item,
                onTap: () => context.pushNamed(
                  RoutesNames.browseDetail,
                  pathParameters: {'type': item.type, 'id': item.id},
                  extra: item,
                ),
              );
            },
          ),
        ),
        // Same explicit "Load more" as the Browse grid.
        if (state.hasMore)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: Center(
                child: state.loadingMore
                    ? const SizedBox(
                        width: 26,
                        height: 26,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : OutlinedButton.icon(
                        onPressed: () => context.read<RecentReleasesCubit>().loadMore(),
                        icon: const Icon(Icons.expand_more_rounded),
                        label: Text(context.tr(TranslationKeys.loadMore)),
                      ),
              ),
            ),
          ),
      ],
    );
  }
}
