import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/features/groups/presentation/bloc/groups_cubit.dart';
import '../../../browse/domain/entities/catalog_item.dart';
import '../bloc/catalog_favorites_cubit.dart';
import '../bloc/catalog_favorites_state.dart';

/// Heart tap on a poster: with one group, toggles it there directly; with
/// several, opens a sheet with one checkbox per group. Errors show a snack.
Future<void> toggleFavorite(BuildContext context, CatalogItem item) async {
  final groups = context.read<GroupsCubit>().state.groups;
  if (groups.isEmpty) {
    context.showSnack(context.tr(TranslationKeys.createGroupFirst));
    return;
  }
  if (groups.length == 1) {
    await _set(context, () => context.read<CatalogFavoritesCubit>().toggle(item, groups.first.id));
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => _FavoriteGroupsSheet(item: item),
  );
}

Future<void> _set(BuildContext context, Future<void> Function() op) async {
  try {
    await op();
  } catch (_) {
    if (context.mounted) context.showSnack(context.tr(TranslationKeys.errorRequestFailed));
  }
}

class _FavoriteGroupsSheet extends StatelessWidget {
  const _FavoriteGroupsSheet({required this.item});

  final CatalogItem item;

  @override
  Widget build(BuildContext context) {
    final groups = context.read<GroupsCubit>().state.groups;
    return SafeArea(
      child: BlocBuilder<CatalogFavoritesCubit, CatalogFavoritesState>(
        builder: (context, state) {
          final saved = state.groupIdsOf(item.id);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(context.tr(TranslationKeys.saveToGroups), style: context.text.titleMedium),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(item.name, style: context.text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final g in groups)
                      CheckboxListTile(
                        value: saved.contains(g.id),
                        title: Text(g.name),
                        secondary: Icon(g.isSolo ? Icons.person_outline_rounded : Icons.groups_2_outlined),
                        onChanged: (v) => _set(
                          context,
                          () => context.read<CatalogFavoritesCubit>().setInGroup(item, g.id, v ?? false),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          );
        },
      ),
    );
  }
}
