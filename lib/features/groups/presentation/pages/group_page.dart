import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/errors/exceptions.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/shared/status_view.dart';
import '/features/favorites/presentation/widgets/favorites_grid.dart';
import '/features/rooms/presentation/pages/rooms_page.dart';
import '/injections/injection.dart';
import '../bloc/group_detail_cubit.dart';
import '../bloc/groups_cubit.dart';
import '../widgets/members_sheet.dart';
import '../widgets/person_avatar.dart';

/// One group: its members at the top, then two tabs — the group's rooms and
/// the group's favorite titles.
class GroupPage extends StatelessWidget {
  const GroupPage({super.key, required this.groupId});

  final int groupId;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => GroupDetailCubit(sl<GroupsCubit>(), groupId)..load(),
      child: _GroupView(groupId: groupId),
    );
  }
}

class _GroupView extends StatelessWidget {
  const _GroupView({required this.groupId});

  final int groupId;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<GroupDetailCubit, GroupDetailState>(
      builder: (context, state) {
        // The list row may already be cached — show its name while loading.
        final listRow = context.read<GroupsCubit>().state.byId(groupId);
        final group = state.group ?? listRow;

        if (state.status == GroupDetailStatus.notFound) {
          return Scaffold(
            appBar: AppBar(),
            body: StatusView(
              icon: Icons.lock_outline_rounded,
              title: context.tr(TranslationKeys.groupNoAccess),
              message: context.tr(TranslationKeys.groupNoAccessHint),
            ),
          );
        }
        if (group == null) {
          return Scaffold(
            appBar: AppBar(),
            body: state.status == GroupDetailStatus.failure
                ? StatusView(
                    icon: Icons.cloud_off_rounded,
                    title: context.tr(TranslationKeys.errorUnknown),
                    message: context.tr(state.errorKey ?? TranslationKeys.errorUnknown),
                    actionLabel: context.tr(TranslationKeys.retry),
                    onAction: context.read<GroupDetailCubit>().load,
                  )
                : const Center(child: CircularProgressIndicator()),
          );
        }

        return DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: Text(group.name),
              actions: [
                if (state.group != null) _MuteButton(muted: state.group!.muted),
                IconButton(
                  tooltip: context.tr(TranslationKeys.members),
                  icon: const Icon(Icons.manage_accounts_outlined),
                  onPressed: () => MembersSheet.show(context),
                ),
              ],
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(104),
                child: Column(
                  children: [
                    InkWell(
                      onTap: () => MembersSheet.show(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        child: Row(
                          children: [
                            AvatarStack(
                              people: [
                                for (final m in group.members) (name: m.name, url: m.avatarUrl),
                              ],
                              size: 30,
                              max: 8,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                group.isSolo
                                    ? context.tr(TranslationKeys.justMe)
                                    : '${group.memberCount} ${context.tr(TranslationKeys.membersCount)}',
                                style: context.text.bodyMedium,
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded),
                          ],
                        ),
                      ),
                    ),
                    TabBar(
                      tabs: [
                        Tab(text: context.tr(TranslationKeys.roomsTab)),
                        Tab(text: context.tr(TranslationKeys.favoritesTab)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            body: TabBarView(
              children: [
                RoomsPage(groupId: groupId),
                FavoritesGrid(groupId: groupId),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Bell / bell-off in the header: mutes the group's notifications for me.
/// Flips at once; on failure the cubit flips it back and a snack explains.
class _MuteButton extends StatelessWidget {
  const _MuteButton({required this.muted});

  final bool muted;

  Future<void> _toggle(BuildContext context) async {
    final next = !muted;
    try {
      final result = await context.read<GroupDetailCubit>().setMuted(next);
      if (context.mounted) {
        context.showSnack(
          context.tr(result ? TranslationKeys.groupMuted : TranslationKeys.groupUnmuted),
        );
      }
    } on ServerException catch (e) {
      if (context.mounted) context.showSnack(context.tr(e.message));
    } catch (_) {
      if (context.mounted) context.showSnack(context.tr(TranslationKeys.errorUnknown));
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: context.tr(muted ? TranslationKeys.unmuteGroup : TranslationKeys.muteGroup),
      icon: Icon(
        muted ? Icons.notifications_off_outlined : Icons.notifications_none_rounded,
      ),
      onPressed: () => _toggle(context),
    );
  }
}
