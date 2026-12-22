import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/injections/injection.dart';
import '../../data/imdb_similar_datasource.dart';
import '../../domain/entities/imdb_cast_member.dart';
import '../../domain/entities/imdb_title_card.dart';
import '../bloc/imdb_similar/imdb_similar_cubit.dart';
import '../bloc/imdb_similar/imdb_similar_state.dart';

/// Cast + similar titles shown under a title's details: a row of actor avatars
/// that double as a filter, and a row of poster cards — IMDb's similar list
/// re-ranked by genres / cast / rating, or, once actors are picked, the titles
/// they all appear in. Self-contained — give it an IMDb id and it fetches and
/// renders everything, collapsing to nothing while loading, for unknown ids and
/// on load failures.
class ImdbSimilarSection extends StatelessWidget {
  const ImdbSimilarSection({
    super.key,
    required this.imdbId,
    required this.isSeries,
    required this.onOpen,
  });

  final String imdbId;

  /// Whether the page's title is a series (used when IMDb reports no type).
  final bool isSeries;

  /// Called with the tapped poster card.
  final void Function(ImdbTitleCard title) onOpen;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      // Keyed by id so a page that swaps its title gets a fresh load.
      key: ValueKey(imdbId),
      create: (_) => ImdbSimilarCubit(
        imdbId: imdbId,
        isSeries: isSeries,
        datasource: sl<ImdbSimilarDataSource>(),
      ),
      child: _SimilarView(onOpen: onOpen),
    );
  }
}

class _SimilarView extends StatelessWidget {
  const _SimilarView({required this.onOpen});

  final void Function(ImdbTitleCard title) onOpen;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ImdbSimilarCubit, ImdbSimilarState>(
      builder: (context, state) {
        // Keep the page clean while loading, and never render an empty section.
        if (state.status == ImdbSimilarStatus.loading || state.isEmpty) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (state.cast.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    context.tr(TranslationKeys.imdbCastTitle),
                    style: context.text.titleLarge,
                  ),
                ),
                const SizedBox(height: 12),
                _CastRow(state: state),
                const SizedBox(height: 12),
              ],
              // IMDb has no similar list for some titles; the block then only
              // appears once an actor is picked.
              if (state.hasFilter || state.similar.isNotEmpty) ...[
                _TitlesHeader(state: state),
                const SizedBox(height: 8),
                _TitlesRow(state: state, onOpen: onOpen),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _CastRow extends StatelessWidget {
  const _CastRow({required this.state});

  final ImdbSimilarState state;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ImdbSimilarCubit>();
    return SizedBox(
      height: _CastAvatar.height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: state.cast.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final member = state.cast[i];
          return _CastAvatar(
            member: member,
            selected: state.selectedActorIds.contains(member.id),
            onTap: () => cubit.toggleActor(member.id),
          );
        },
      ),
    );
  }
}

class _CastAvatar extends StatelessWidget {
  const _CastAvatar({required this.member, required this.selected, required this.onTap});

  final ImdbCastMember member;
  final bool selected;
  final VoidCallback onTap;

  static const double _width = 76;
  static const double _photo = 64;
  static const double height = 112;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: _width,
          child: Column(
            children: [
              _avatar(context),
              const SizedBox(height: 6),
              // Takes whatever is left, so larger system fonts clip instead of
              // overflowing the fixed-height row.
              Expanded(
                child: Text(
                  member.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: context.text.bodySmall?.copyWith(
                    color: selected ? context.colors.primary : null,
                    fontWeight: selected ? FontWeight.w700 : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _avatar(BuildContext context) {
    final fallback = Container(
      color: context.colors.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(Icons.person_rounded, color: context.colors.onSurfaceVariant),
    );
    return SizedBox(
      width: _photo,
      height: _photo,
      child: Stack(
        children: [
          // The ring is always laid out (transparent when idle) so selecting
          // an actor doesn't resize the photo.
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? context.colors.primary : Colors.transparent,
                width: 2,
              ),
            ),
            child: ClipOval(
              child: SizedBox.expand(
                child: member.photo == null
                    ? fallback
                    : CachedNetworkImage(
                        imageUrl: member.photo!,
                        fit: BoxFit.cover,
                        // Head-shots keep the face in the upper part.
                        alignment: Alignment.topCenter,
                        placeholder: (_, _) =>
                            Container(color: context.colors.surfaceContainerHighest),
                        errorWidget: (_, _, _) => fallback,
                      ),
              ),
            ),
          ),
          if (selected)
            PositionedDirectional(
              end: 0,
              bottom: 0,
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: context.colors.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: context.colors.surface, width: 2),
                ),
                child: Icon(Icons.check_rounded, size: 12, color: context.colors.onPrimary),
              ),
            ),
        ],
      ),
    );
  }
}

class _TitlesHeader extends StatelessWidget {
  const _TitlesHeader({required this.state});

  final ImdbSimilarState state;

  @override
  Widget build(BuildContext context) {
    final label = state.hasFilter
        ? context
              .tr(TranslationKeys.imdbTitlesWith)
              .replaceAll('{names}', _joinNames(context, state.selectedCast))
        : context.tr(TranslationKeys.imdbSimilarTitle);
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
      // Fixed height so the header doesn't grow when the Clear button appears.
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.titleLarge,
              ),
            ),
            if (state.hasFilter)
              TextButton(
                onPressed: context.read<ImdbSimilarCubit>().clearFilter,
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                child: Text(context.tr(TranslationKeys.imdbClearFilter)),
              ),
          ],
        ),
      ),
    );
  }

  /// `A`, `A and B`, `A, B and C` (with the locale's own "and" and comma).
  static String _joinNames(BuildContext context, List<ImdbCastMember> cast) {
    final names = [for (final c in cast) c.name];
    if (names.isEmpty) return '';
    if (names.length == 1) return names.first;
    final comma = Directionality.of(context) == TextDirection.rtl ? '، ' : ', ';
    return context
        .tr(TranslationKeys.imdbNamesAnd)
        .replaceAll('{a}', names.sublist(0, names.length - 1).join(comma))
        .replaceAll('{b}', names.last);
  }
}

class _TitlesRow extends StatelessWidget {
  const _TitlesRow({required this.state, required this.onOpen});

  final ImdbSimilarState state;
  final void Function(ImdbTitleCard title) onOpen;

  @override
  Widget build(BuildContext context) {
    // Spinner, empty text and cards all share one height so the page below
    // never jumps while the filter changes.
    if (state.filterLoading) {
      return const SizedBox(
        height: _TitleCard.height,
        child: Center(
          child: SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
        ),
      );
    }
    final titles = state.titles;
    if (titles.isEmpty) {
      return SizedBox(
        height: _TitleCard.height,
        child: Center(
          child: Text(
            context.tr(TranslationKeys.imdbNoTitlesFound),
            style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant),
          ),
        ),
      );
    }
    return SizedBox(
      height: _TitleCard.height,
      child: ListView.separated(
        // A new filter starts from the first card, not the old scroll offset.
        key: ValueKey(ImdbSimilarState.actorsKey(state.selectedActorIds)),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: titles.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) =>
            _TitleCard(title: titles[i], onTap: () => onOpen(titles[i])),
      ),
    );
  }
}

class _TitleCard extends StatelessWidget {
  const _TitleCard({required this.title, required this.onTap});

  final ImdbTitleCard title;
  final VoidCallback onTap;

  static const double _width = 120;
  static const double height = 232;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: _width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _poster(context),
            const SizedBox(height: 8),
            Text(
              title.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            // Takes whatever is left, so larger system fonts clip instead of
            // overflowing the fixed-height row.
            Expanded(child: ClipRect(child: _metaLine(context))),
          ],
        ),
      ),
    );
  }

  Widget _poster(BuildContext context) {
    final fallback = Container(
      color: context.colors.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(
        title.isSeries ? Icons.tv_rounded : Icons.movie_rounded,
        color: context.colors.onSurfaceVariant,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: title.poster == null
            ? fallback
            : CachedNetworkImage(
                imageUrl: title.poster!,
                fit: BoxFit.cover,
                placeholder: (_, _) =>
                    Container(color: context.colors.surfaceContainerHighest),
                errorWidget: (_, _, _) => fallback,
              ),
      ),
    );
  }

  Widget _metaLine(BuildContext context) {
    final muted = context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant);
    // One rich text rather than a Row, so a narrow card or a large system font
    // ellipsises the line instead of overflowing.
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: Text.rich(
        TextSpan(
          children: [
            if (title.year != null) TextSpan(text: '${title.year}'),
            if (title.year != null && title.rating != null) const TextSpan(text: '  ·  '),
            if (title.rating != null) ...[
              const WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(end: 2),
                  child: Icon(Icons.star_rounded, size: 14, color: Colors.amber),
                ),
              ),
              TextSpan(text: title.rating!.toStringAsFixed(1)),
            ],
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: muted,
      ),
    );
  }
}
