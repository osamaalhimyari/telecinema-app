import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '/features/releases/presentation/bloc/releases_cubit.dart';
import '/core/errors/exceptions.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/shared/status_view.dart';
import '/features/ai/presentation/moby_face.dart';
import '/features/ai/presentation/moby_helper.dart';
import '/features/app_update/presentation/widgets/update_button.dart';
import '/features/cache/data/cache_manager.dart';
import '/features/operations/presentation/widgets/operations_button.dart';
import '/features/rooms/presentation/widgets/settings_sheet.dart';
import '/features/tv/presentation/pages/tv_groups_page.dart';
import '/injections/injection.dart';
import '/routes/routes_names.dart';
import '../../domain/entities/group.dart';
import '../bloc/groups_cubit.dart';
import '../bloc/groups_state.dart';
import '../bloc/public_groups_cubit.dart';
import '../widgets/group_dialogs.dart';
import '../widgets/person_avatar.dart';
import '../widgets/public_badge.dart';
import '../widgets/public_group_tile.dart';

/// First tab: the signed-in user's groups, then every public group in a
/// "Public groups" section under them. Nobody sees a private group they were
/// not invited to. A group with one member is a "watch alone" group.
class GroupsPage extends StatelessWidget {
  const GroupsPage({super.key});

  Future<void> _create(BuildContext context) async {
    final name = await showGroupNameDialog(
      context,
      title: context.tr(TranslationKeys.newGroup),
    );
    if (name == null || !context.mounted) return;
    try {
      final group = await context.read<GroupsCubit>().create(name);
      if (context.mounted) {
        context.pushNamed(RoutesNames.group, pathParameters: {'id': '${group.id}'});
      }
    } on ServerException catch (e) {
      if (context.mounted) context.showSnack(context.tr(e.message));
    }
  }

  Future<void> _join(BuildContext context) async {
    final code = await showJoinGroupDialog(context);
    if (code == null || !context.mounted) return;
    try {
      final id = await context.read<GroupsCubit>().join(code);
      if (context.mounted) {
        context.pushNamed(RoutesNames.group, pathParameters: {'id': '$id'});
      }
    } on ServerException catch (e) {
      if (context.mounted) context.showSnack(context.tr(e.message));
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider<PublicGroupsCubit>(
      create: (_) => sl<PublicGroupsCubit>()..load(),
      child: Scaffold(
      appBar: AppBar(
        title: Text(context.tr(TranslationKeys.groupsTitle)),
        actions: [
          const UpdateButton(),
          const OperationsButton(),
          const _ReleasesBell(),
          IconButton(
            tooltip: context.tr(TranslationKeys.socialDownloads),
            onPressed: () => context.pushNamed(RoutesNames.downloads),
            icon: const Icon(Icons.download_rounded),
          ),
          // The rest live in one menu (icon + text). Built when opened, so
          // "Cached videos" still shows only once something is cached.
          PopupMenuButton<_MenuAction>(
            tooltip: context.tr(TranslationKeys.moreOptions),
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (action) => switch (action) {
              _MenuAction.tv => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute(builder: (_) => const TvGroupsPage()),
              ),
              _MenuAction.cached => context.pushNamed(RoutesNames.cached),
              _MenuAction.join => _join(context),
              _MenuAction.settings => SettingsSheet.show(context),
            },
            itemBuilder: (context) => [
              _menuItem(context, _MenuAction.tv, Icons.live_tv_rounded, TranslationKeys.tvTitle),
              if (sl<CacheManager>().list().isNotEmpty)
                _menuItem(context, _MenuAction.cached, Icons.download_for_offline_outlined, TranslationKeys.cachedVideos),
              _menuItem(context, _MenuAction.join, Icons.group_add_outlined, TranslationKeys.joinGroup),
              _menuItem(context, _MenuAction.settings, Icons.settings_outlined, TranslationKeys.settings),
            ],
          ),
        ],
      ),
      // Moby floats on the start side, "New group" stays on the end side.
      floatingActionButton: Padding(
        padding: const EdgeInsetsDirectional.only(start: 32),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            MobyButton(
              tooltip: context.tr(TranslationKeys.mobyHelper),
              onPressed: () => askMoby(context),
            ),
            FloatingActionButton.extended(
              onPressed: () => _create(context),
              icon: const Icon(Icons.add_rounded),
              label: Text(context.tr(TranslationKeys.newGroup)),
            ),
          ],
        ),
      ),
      body: const _GroupsBody(),
      ),
    );
  }
}

/// My groups, then the "Public groups" section (only when there are any).
class _GroupsBody extends StatelessWidget {
  const _GroupsBody();

  @override
  Widget build(BuildContext context) {
    // Each load of my groups (opening, pull to refresh, joining, leaving,
    // making a group public…) also refreshes the public list under them.
    return BlocListener<GroupsCubit, GroupsState>(
      listenWhen: (a, b) => a.status != b.status && b.status == GroupsStatus.success,
      listener: (context, _) => context.read<PublicGroupsCubit>().load(),
      child: BlocBuilder<GroupsCubit, GroupsState>(
        builder: (context, state) {
          final cubit = context.read<GroupsCubit>();
          final public = context.watch<PublicGroupsCubit>().state;
          final mine = state.groups;
          final others = public.groups;
          if (mine.isEmpty && others.isEmpty) {
            return switch (state.status) {
              GroupsStatus.initial || GroupsStatus.loading =>
                const Center(child: CircularProgressIndicator()),
              GroupsStatus.failure => StatusView(
                icon: Icons.cloud_off_rounded,
                title: context.tr(TranslationKeys.errorUnknown),
                message: context.tr(state.errorKey ?? TranslationKeys.errorUnknown),
                actionLabel: context.tr(TranslationKeys.retry),
                onAction: cubit.load,
              ),
              GroupsStatus.success => RefreshIndicator(
                onRefresh: cubit.load,
                child: ListView(
                  children: [
                    SizedBox(height: MediaQuery.sizeOf(context).height * 0.18),
                    StatusView(
                      icon: Icons.groups_2_outlined,
                      title: context.tr(TranslationKeys.groupsEmpty),
                      message: context.tr(TranslationKeys.groupsEmptyHint),
                    ),
                  ],
                ),
              ),
            };
          }
          // One list: my groups (or their loading / error / empty state, so a
          // user with no group still sees the public ones), the section title,
          // then the public groups.
          final mineCount = mine.isEmpty ? 1 : mine.length;
          return RefreshIndicator(
            onRefresh: cubit.load,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              itemCount: mineCount + (others.isEmpty ? 0 : others.length + 1),
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                if (i < mineCount) {
                  return mine.isEmpty ? _noGroups(context, state) : _GroupTile(group: mine[i]);
                }
                if (i == mineCount) return const _SectionTitle(TranslationKeys.publicGroups);
                final group = others[i - mineCount - 1];
                return PublicGroupTile(
                  group: group,
                  joining: public.joiningId == group.id,
                  busy: public.joiningId != null,
                );
              },
            ),
          );
        },
      ),
    );
  }

  /// Shown in place of my groups when I have none but public groups exist.
  Widget _noGroups(BuildContext context, GroupsState state) {
    return switch (state.status) {
      GroupsStatus.initial || GroupsStatus.loading => const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      ),
      GroupsStatus.failure => StatusView(
        icon: Icons.cloud_off_rounded,
        title: context.tr(TranslationKeys.errorUnknown),
        message: context.tr(state.errorKey ?? TranslationKeys.errorUnknown),
        actionLabel: context.tr(TranslationKeys.retry),
        onAction: context.read<GroupsCubit>().load,
      ),
      GroupsStatus.success => StatusView(
        icon: Icons.groups_2_outlined,
        title: context.tr(TranslationKeys.groupsEmpty),
        message: context.tr(TranslationKeys.groupsEmptyHint),
      ),
    };
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.labelKey);

  final String labelKey;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 10, 4, 0),
      child: Row(
        children: [
          Icon(Icons.public_rounded, size: 18, color: context.colors.onSurfaceVariant),
          const SizedBox(width: 8),
          Text(
            context.tr(labelKey),
            style: context.text.titleSmall?.copyWith(color: context.colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _GroupTile extends StatelessWidget {
  const _GroupTile({required this.group});

  final Group group;

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      group.isSolo
          ? context.tr(TranslationKeys.justMe)
          : '${group.memberCount} ${context.tr(TranslationKeys.membersCount)}',
      '${group.roomCount} ${context.tr(TranslationKeys.roomsCount)}',
    ].join(' · ');
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          await context.pushNamed(RoutesNames.group, pathParameters: {'id': '${group.id}'});
          if (context.mounted) context.read<GroupsCubit>().load();
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: context.colors.primaryContainer,
                child: Icon(
                  group.isSolo ? Icons.person_rounded : Icons.groups_2_rounded,
                  color: context.colors.onPrimaryContainer,
                ),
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
                        if (group.isOwner) ...[
                          const SizedBox(width: 6),
                          Icon(Icons.star_rounded, size: 16, color: context.colors.primary),
                        ],
                        if (group.isPublic) ...[
                          const SizedBox(width: 6),
                          const PublicBadge(),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(subtitle, style: context.text.bodySmall),
                  ],
                ),
              ),
              if (!group.isSolo)
                AvatarStack(
                  people: [for (final m in group.members) (name: m.name, url: m.avatarUrl)],
                  size: 26,
                ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}

enum _MenuAction { tv, cached, join, settings }

PopupMenuItem<_MenuAction> _menuItem(BuildContext context, _MenuAction value, IconData icon, String labelKey) {
  return PopupMenuItem<_MenuAction>(
    value: value,
    child: Row(
      children: [
        Icon(icon, size: 20, color: context.colors.onSurfaceVariant),
        const SizedBox(width: 12),
        Text(context.tr(labelKey)),
      ],
    ),
  );
}

/// The bell: new episodes / movie releases of my groups' favorites, with the
/// count not yet seen on this device.
class _ReleasesBell extends StatelessWidget {
  const _ReleasesBell();

  @override
  Widget build(BuildContext context) {
    final unread = context.select<ReleasesCubit, int>((c) => c.state.unread);
    return IconButton(
      tooltip: context.tr(TranslationKeys.releasesTitle),
      onPressed: () => context.pushNamed(RoutesNames.releases),
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text(unread > 99 ? '99+' : '$unread'),
        child: const Icon(Icons.notifications_none_rounded),
      ),
    );
  }
}
