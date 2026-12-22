import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '/core/errors/exceptions.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/shared/status_view.dart';
import '/injections/injection.dart';
import '/routes/routes_names.dart';
import '../../domain/entities/group.dart';
import '../bloc/public_groups_cubit.dart';
import '../widgets/person_avatar.dart';
import '../widgets/public_badge.dart';

/// Every public group. Join one directly (no invite code), or open it when
/// already a member.
class PublicGroupsPage extends StatelessWidget {
  const PublicGroupsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<PublicGroupsCubit>(
      create: (_) => sl<PublicGroupsCubit>()..load(),
      child: const _PublicGroupsView(),
    );
  }
}

class _PublicGroupsView extends StatelessWidget {
  const _PublicGroupsView();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr(TranslationKeys.publicGroups))),
      body: BlocBuilder<PublicGroupsCubit, PublicGroupsState>(
        builder: (context, state) {
          final cubit = context.read<PublicGroupsCubit>();
          switch (state.status) {
            case PublicGroupsStatus.loading:
              return const Center(child: CircularProgressIndicator());
            case PublicGroupsStatus.failure when state.groups.isEmpty:
              return StatusView(
                icon: Icons.cloud_off_rounded,
                title: context.tr(TranslationKeys.errorUnknown),
                message: context.tr(state.errorKey ?? TranslationKeys.errorUnknown),
                actionLabel: context.tr(TranslationKeys.retry),
                onAction: cubit.load,
              );
            default:
              break;
          }
          if (state.groups.isEmpty) {
            return RefreshIndicator(
              onRefresh: cubit.load,
              child: ListView(
                children: [
                  SizedBox(height: MediaQuery.sizeOf(context).height * 0.18),
                  StatusView(
                    icon: Icons.public_off_rounded,
                    title: context.tr(TranslationKeys.publicGroupsEmpty),
                    message: context.tr(TranslationKeys.publicGroupsEmptyHint),
                  ),
                ],
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: cubit.load,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              itemCount: state.groups.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) => _PublicGroupTile(
                group: state.groups[i],
                joining: state.joiningId == state.groups[i].id,
                busy: state.joiningId != null,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PublicGroupTile extends StatelessWidget {
  const _PublicGroupTile({required this.group, required this.joining, required this.busy});

  final Group group;
  final bool joining;
  final bool busy;

  Future<void> _open(BuildContext context, int id) async {
    await context.pushNamed(RoutesNames.group, pathParameters: {'id': '$id'});
    if (context.mounted) context.read<PublicGroupsCubit>().load();
  }

  Future<void> _join(BuildContext context) async {
    final cubit = context.read<PublicGroupsCubit>();
    try {
      final id = await cubit.join(group.id);
      if (context.mounted) await _open(context, id);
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
