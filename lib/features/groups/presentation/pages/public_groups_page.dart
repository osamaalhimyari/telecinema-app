import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/shared/status_view.dart';
import '/injections/injection.dart';
import '../bloc/public_groups_cubit.dart';
import '../widgets/public_group_tile.dart';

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
              itemBuilder: (context, i) => PublicGroupTile(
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
