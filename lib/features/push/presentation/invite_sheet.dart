import 'package:material_ui/material_ui.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/network/api_client.dart';
import '/features/groups/data/datasources/groups_remote_datasource.dart';
import '/features/groups/domain/entities/group.dart';
import '/features/groups/presentation/widgets/person_avatar.dart';
import '/injections/injection.dart';

/// "Invite to watch": sends a push notification about the room [slug] to its
/// group — everyone else, or one chosen member.
Future<void> showInviteSheet(
  BuildContext context, {
  required String slug,
  required int groupId,
  required int? myUserId,
}) async {
  final target = await showModalBottomSheet<Object>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => _InviteSheet(groupId: groupId, myUserId: myUserId),
  );
  if (target == null || !context.mounted) return;

  String message;
  try {
    final res = await sl<ApiClient>().post(
      '/rooms/$slug/invite',
      data: target is int ? {'userIds': [target]} : <String, dynamic>{},
    );
    if (!context.mounted) return;
    if (!res.success) {
      message = context.tr(TranslationKeys.notificationsUnavailable);
    } else {
      final data = res.data;
      final devices = data is Map ? data['devices'] : null;
      final sent = data is Map ? data['sent'] : null;
      message = context.tr(
        devices == 0
            ? TranslationKeys.inviteNoDevices
            : sent == 0
                ? TranslationKeys.inviteFailed
                : TranslationKeys.inviteSent,
      );
    }
  } catch (_) {
    if (!context.mounted) return;
    message = context.tr(TranslationKeys.notificationsUnavailable);
  }
  if (context.mounted) context.showSnack(message);
}

/// Pops with `'all'` or the chosen member's user id.
class _InviteSheet extends StatefulWidget {
  const _InviteSheet({required this.groupId, required this.myUserId});

  final int groupId;
  final int? myUserId;

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  late final Future<List<GroupMember>> _members = _load();

  Future<List<GroupMember>> _load() async {
    try {
      final group = await sl<GroupsRemoteDataSource>().get(widget.groupId);
      return group.members
          .where((m) => m.id != widget.myUserId)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                context.tr(TranslationKeys.inviteToWatch),
                style: context.text.titleMedium,
              ),
            ),
            Flexible(
              child: FutureBuilder<List<GroupMember>>(
                future: _members,
                builder: (context, snap) {
                  final members = snap.data ?? const <GroupMember>[];
                  return ListView(
                    shrinkWrap: true,
                    children: [
                      ListTile(
                        leading: const CircleAvatar(
                          radius: 16,
                          child: Icon(Icons.groups_rounded, size: 18),
                        ),
                        title: Text(context.tr(TranslationKeys.inviteAll)),
                        onTap: () => Navigator.of(context).pop('all'),
                      ),
                      if (snap.connectionState != ConnectionState.done)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                      for (final m in members)
                        ListTile(
                          leading: PersonAvatar(name: m.name, url: m.avatarUrl),
                          title: Text(m.name),
                          onTap: () => Navigator.of(context).pop(m.id),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
