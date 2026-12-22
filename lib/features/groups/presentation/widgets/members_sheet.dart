import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '/core/errors/exceptions.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/logic/auth/auth_cubit.dart';
import '../../domain/entities/group.dart';
import '../bloc/group_detail_cubit.dart';
import 'group_dialogs.dart';
import 'person_avatar.dart';

/// Members of the open group plus the owner's tools: invite link/QR, the
/// public switch, remove a member, rename, delete. A member can leave. The
/// owner cannot leave.
class MembersSheet extends StatelessWidget {
  const MembersSheet({super.key});

  /// [context] must be under the group page's [GroupDetailCubit].
  static Future<void> show(BuildContext context) {
    final cubit = context.read<GroupDetailCubit>();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => BlocProvider.value(value: cubit, child: const MembersSheet()),
    );
  }

  /// Runs [op], showing a server error as a snack.
  static Future<bool> _run(BuildContext context, Future<void> Function() op) async {
    try {
      await op();
      return true;
    } on ServerException catch (e) {
      if (context.mounted) context.showSnack(context.tr(e.message));
    } catch (_) {
      if (context.mounted) context.showSnack(context.tr(TranslationKeys.errorUnknown));
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final myId = context.read<AuthCubit>().state.user?.id;
    return BlocBuilder<GroupDetailCubit, GroupDetailState>(
      builder: (context, state) {
        final group = state.group;
        if (group == null) {
          return const SizedBox(height: 160, child: Center(child: CircularProgressIndicator()));
        }
        final cubit = context.read<GroupDetailCubit>();
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          maxChildSize: 0.95,
          builder: (context, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              Text(group.name, style: context.text.titleLarge),
              const SizedBox(height: 4),
              Text(
                context.tr(
                  group.isPublic ? TranslationKeys.groupPublicHint : TranslationKeys.groupPrivateHint,
                ),
                style: context.text.bodySmall,
              ),
              const SizedBox(height: 16),
              if (group.isOwner) _InviteCard(group: group, state: state),
              // Owner only: list the group in "Public groups" so anyone can
              // join. The legacy (pre-groups) group stays private.
              if (group.isOwner && !group.isLegacy)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.public_rounded),
                  title: Text(context.tr(TranslationKeys.makePublic)),
                  subtitle: Text(context.tr(TranslationKeys.makePublicHint)),
                  value: group.isPublic,
                  onChanged: state.busy ? null : (v) => _run(context, () => cubit.setPublic(v)),
                ),
              const SizedBox(height: 8),
              Text(context.tr(TranslationKeys.members), style: context.text.titleSmall),
              for (final m in group.members)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: PersonAvatar(name: m.name, url: m.avatarUrl, size: 36),
                  title: Text(m.id == myId ? '${m.name} (${context.tr(TranslationKeys.you)})' : m.name),
                  subtitle: m.isOwner ? Text(context.tr(TranslationKeys.owner)) : null,
                  trailing: group.isOwner && !m.isOwner
                      ? IconButton(
                          tooltip: context.tr(TranslationKeys.removeMember),
                          icon: Icon(Icons.person_remove_outlined, color: context.colors.error),
                          onPressed: () async {
                            final ok = await confirmDialog(
                              context,
                              title: context.tr(TranslationKeys.removeMember),
                              message: '${m.name} — ${context.tr(TranslationKeys.removeMemberConfirm)}',
                              confirmLabel: context.tr(TranslationKeys.remove),
                              destructive: true,
                            );
                            if (ok && context.mounted) {
                              await _run(context, () => cubit.removeMember(m.id));
                            }
                          },
                        )
                      : null,
                ),
              const Divider(height: 24),
              if (group.isOwner) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.edit_outlined),
                  title: Text(context.tr(TranslationKeys.renameGroup)),
                  onTap: () async {
                    final name = await showGroupNameDialog(
                      context,
                      title: context.tr(TranslationKeys.renameGroup),
                      initial: group.name,
                    );
                    if (name != null && context.mounted) {
                      await _run(context, () => cubit.rename(name));
                    }
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.delete_outline_rounded, color: context.colors.error),
                  title: Text(
                    context.tr(TranslationKeys.deleteGroup),
                    style: TextStyle(color: context.colors.error),
                  ),
                  subtitle: Text(context.tr(TranslationKeys.deleteGroupHint)),
                  onTap: () async {
                    final ok = await confirmDialog(
                      context,
                      title: context.tr(TranslationKeys.deleteGroup),
                      message: context.tr(TranslationKeys.deleteGroupConfirm),
                      confirmLabel: context.tr(TranslationKeys.delete),
                      destructive: true,
                    );
                    if (!ok || !context.mounted) return;
                    final done = await _run(context, cubit.delete);
                    if (done && context.mounted) {
                      Navigator.of(context).pop(); // sheet
                      if (context.mounted && context.canPop()) context.pop(); // group page
                    }
                  },
                ),
              ] else if (myId != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.logout_rounded, color: context.colors.error),
                  title: Text(
                    context.tr(TranslationKeys.leaveGroup),
                    style: TextStyle(color: context.colors.error),
                  ),
                  onTap: () async {
                    final ok = await confirmDialog(
                      context,
                      title: context.tr(TranslationKeys.leaveGroup),
                      message: context.tr(TranslationKeys.leaveGroupConfirm),
                      confirmLabel: context.tr(TranslationKeys.leaveGroup),
                      destructive: true,
                    );
                    if (!ok || !context.mounted) return;
                    final done = await _run(context, () => cubit.leave(myId));
                    if (done && context.mounted) {
                      Navigator.of(context).pop();
                      if (context.mounted && context.canPop()) context.pop();
                    }
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Owner-only: create/reset the invite link, share it, show its QR, or turn
/// invites off.
class _InviteCard extends StatelessWidget {
  const _InviteCard({required this.group, required this.state});

  final Group group;
  final GroupDetailState state;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<GroupDetailCubit>();
    final invite = state.invite;
    final hasCode = invite != null || group.inviteCode != null;
    final code = invite?.code ?? group.inviteCode;
    final url = invite?.url;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.link_rounded, color: context.colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(context.tr(TranslationKeys.inviteMembers), style: context.text.titleSmall),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(context.tr(TranslationKeys.inviteHint), style: context.text.bodySmall),
            const SizedBox(height: 12),
            if (url != null && url.isNotEmpty) ...[
              Center(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: QrImageView(data: url, size: 170, backgroundColor: Colors.white),
                ),
              ),
              const SizedBox(height: 8),
              Center(child: SelectableText(url, style: context.text.bodySmall, textAlign: TextAlign.center)),
              const SizedBox(height: 8),
            ] else if (code != null) ...[
              Text('${context.tr(TranslationKeys.inviteCode)}: $code', style: context.text.bodyMedium),
              const SizedBox(height: 8),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (url != null && url.isNotEmpty) ...[
                  OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: url));
                      if (context.mounted) context.showSnack(context.tr(TranslationKeys.linkCopied));
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: Text(context.tr(TranslationKeys.copyLink)),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => SharePlus.instance.share(ShareParams(text: url, subject: group.name)),
                    icon: const Icon(Icons.ios_share_rounded, size: 18),
                    label: Text(context.tr(TranslationKeys.share)),
                  ),
                ],
                FilledButton.tonalIcon(
                  onPressed: state.busy
                      ? null
                      : () => MembersSheet._run(context, () async => cubit.createInvite()),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(context.tr(hasCode ? TranslationKeys.resetInvite : TranslationKeys.createInvite)),
                ),
                if (hasCode)
                  TextButton(
                    onPressed: state.busy ? null : () => MembersSheet._run(context, cubit.disableInvite),
                    child: Text(context.tr(TranslationKeys.disableInvite)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
