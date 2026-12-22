import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '/core/constants/categories.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/shared/status_view.dart';
import '/features/groups/presentation/bloc/groups_cubit.dart';
import '/features/groups/presentation/bloc/groups_state.dart';
import '/injections/injection.dart';
import '/routes/routes_names.dart';
import '../../domain/entities/room_share.dart';
import '../../domain/entities/room_type.dart';
import '../bloc/copy_room/copy_room_cubit.dart';
import '../bloc/copy_room/copy_room_state.dart';

/// Opened from a copy-room link (`/r/<token>`): previews the shared room, lets
/// the user pick one of their groups (default: the last used one) and copies
/// the room there, then opens the new room.
class CopyRoomPage extends StatelessWidget {
  const CopyRoomPage({super.key, required this.token});

  final String token;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<CopyRoomCubit>(
      create: (_) => sl<CopyRoomCubit>(param1: token)..load(),
      child: const _CopyRoomView(),
    );
  }
}

class _CopyRoomView extends StatelessWidget {
  const _CopyRoomView();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr(TranslationKeys.copyRoomTitle))),
      body: BlocConsumer<CopyRoomCubit, CopyRoomState>(
        listenWhen: (a, b) =>
            a.copiedSlug != b.copiedSlug || (a.copying && !b.copying && b.errorKey != null),
        listener: (context, state) {
          final slug = state.copiedSlug;
          if (slug != null && slug.isNotEmpty) {
            context.pushReplacementNamed(RoutesNames.room, pathParameters: {'slug': slug});
          } else if (state.errorKey != null) {
            context.showSnack(context.tr(state.errorKey!));
          }
        },
        builder: (context, state) {
          final cubit = context.read<CopyRoomCubit>();
          final preview = state.preview;
          if (state.status == CopyRoomStatus.loading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (state.status == CopyRoomStatus.failure || preview == null) {
            return StatusView(
              icon: Icons.link_off_rounded,
              title: context.tr(state.errorKey ?? TranslationKeys.errorUnknown),
              actionLabel: context.tr(TranslationKeys.retry),
              onAction: cubit.load,
            );
          }
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _PreviewCard(preview: preview),
                  const SizedBox(height: 20),
                  Text(context.tr(TranslationKeys.group), style: context.text.titleSmall),
                  const SizedBox(height: 8),
                  _GroupPicker(copying: state.copying),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.preview});

  final SharedRoomPreview preview;

  @override
  Widget build(BuildContext context) {
    final category = preview.category;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(aspectRatio: 16 / 9, child: _thumbnail(context)),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(preview.name, style: context.text.titleLarge),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _chip(context, Icons.play_circle_outline_rounded, context.tr(_typeLabelKey(preview.roomType))),
                    if (category != null)
                      _chip(context, Icons.label_outline_rounded, context.tr(categoryLabelKey(category))),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(BuildContext context, IconData icon, String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: context.colors.secondaryContainer,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: context.colors.onSecondaryContainer),
        const SizedBox(width: 4),
        Text(label, style: context.text.labelMedium?.copyWith(color: context.colors.onSecondaryContainer)),
      ],
    ),
  );

  Widget _thumbnail(BuildContext context) {
    final url = preview.thumbnailUrl;
    if (url == null) return _fallback(context);
    if (url.toLowerCase().endsWith('.svg')) {
      return SvgPicture.network(url, fit: BoxFit.cover, placeholderBuilder: (_) => _fallback(context));
    }
    return Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => _fallback(context));
  }

  Widget _fallback(BuildContext context) => ColoredBox(
    color: context.colors.primary.withValues(alpha: 0.15),
    child: Center(
      child: Icon(Icons.movie_outlined, size: 40, color: context.colors.primary.withValues(alpha: 0.7)),
    ),
  );

  static String _typeLabelKey(RoomType type) => switch (type) {
    RoomType.upload => TranslationKeys.typeUpload,
    RoomType.download => TranslationKeys.typeDownload,
    RoomType.external => TranslationKeys.typeExternal,
    RoomType.torrent => TranslationKeys.typeTorrent,
    RoomType.youtube => TranslationKeys.typeYoutube,
    RoomType.telegram => TranslationKeys.typeTelegram,
    RoomType.tv => TranslationKeys.tvTitle,
    RoomType.local => TranslationKeys.typeLocal,
    RoomType.empty => TranslationKeys.typeEmpty,
    RoomType.stream => TranslationKeys.typeStream,
  };
}

/// The user's groups (app-wide [GroupsCubit], which may still be loading on a
/// cold deep link) and the copy button.
class _GroupPicker extends StatelessWidget {
  const _GroupPicker({required this.copying});

  final bool copying;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<GroupsCubit, GroupsState>(
      builder: (context, groups) {
        if (groups.groups.isEmpty) {
          if (groups.status == GroupsStatus.success) {
            return Text(context.tr(TranslationKeys.createGroupFirst));
          }
          if (groups.status == GroupsStatus.failure) {
            return Text(context.tr(groups.errorKey ?? TranslationKeys.errorUnknown));
          }
          return const Center(child: CircularProgressIndicator());
        }
        final cubit = context.watch<CopyRoomCubit>();
        final selected = cubit.effectiveGroupId([for (final g in groups.groups) g.id]);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<int>(
              key: ValueKey(selected),
              initialValue: selected,
              isExpanded: true,
              decoration: InputDecoration(
                hintText: context.tr(TranslationKeys.chooseGroup),
                prefixIcon: const Icon(Icons.groups_2_outlined),
              ),
              items: [
                for (final g in groups.groups)
                  DropdownMenuItem(value: g.id, child: Text(g.name, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: copying
                  ? null
                  : (v) {
                      if (v != null) cubit.setGroup(v);
                    },
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: copying || selected == null ? null : () => cubit.copyTo(selected),
              icon: copying
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.copy_all_rounded),
              label: Text(context.tr(TranslationKeys.copyToGroup)),
            ),
          ],
        );
      },
    );
  }
}
