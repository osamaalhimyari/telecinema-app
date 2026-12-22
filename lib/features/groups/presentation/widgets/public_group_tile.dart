import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '/core/errors/exceptions.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/routes/routes_names.dart';
import '../../domain/entities/group.dart';
import '../bloc/public_groups_cubit.dart';
import 'person_avatar.dart';
import 'public_badge.dart';

/// One public group: "Join" (no invite code), or "Open" when already a member.
/// Needs a [PublicGroupsCubit] above it. Used by the Groups tab's "Public
/// groups" section and by the public groups page.
class PublicGroupTile extends StatelessWidget {
  const PublicGroupTile({super.key, required this.group, required this.joining, required this.busy});

  final Group group;
  final bool joining;
  final bool busy;

  // The router and the cubit are taken before any wait: joining reloads the
  // lists around this tile, which may rebuild it meanwhile.
  Future<void> _open(BuildContext context, int id) async {
    final cubit = context.read<PublicGroupsCubit>();
    await GoRouter.of(context).pushNamed(RoutesNames.group, pathParameters: {'id': '$id'});
    cubit.load();
  }

  Future<void> _join(BuildContext context) async {
    final cubit = context.read<PublicGroupsCubit>();
    final router = GoRouter.of(context);
    try {
      final id = await cubit.join(group.id);
      await router.pushNamed(RoutesNames.group, pathParameters: {'id': '$id'});
      cubit.load();
    } on ServerException catch (e) {
      if (!context.mounted) return;
      context.showSnack(context.tr(e.message));
      // e.g. the group went private meanwhile: drop it from the list.
      cubit.load();
    } catch (_) {
      if (context.mounted) context.showSnack(context.tr(TranslationKeys.errorUnknown));
    }
  }

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      '${group.memberCount} ${context.tr(TranslationKeys.membersCount)}',
      '${group.roomCount} ${context.tr(TranslationKeys.roomsCount)}',
    ].join(' · ');
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: context.colors.primaryContainer,
              child: Icon(Icons.groups_2_rounded, color: context.colors.onPrimaryContainer),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          group.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const PublicBadge(),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(subtitle, style: context.text.bodySmall),
                  if (group.members.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    AvatarStack(
                      people: [for (final m in group.members) (name: m.name, url: m.avatarUrl)],
                      size: 22,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (group.isMember)
              OutlinedButton(
                onPressed: busy ? null : () => _open(context, group.id),
                child: Text(context.tr(TranslationKeys.openGroup)),
              )
            else
              FilledButton(
                onPressed: busy ? null : () => _join(context),
                child: joining
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(context.tr(TranslationKeys.join)),
              ),
          ],
        ),
      ),
    );
  }
}
