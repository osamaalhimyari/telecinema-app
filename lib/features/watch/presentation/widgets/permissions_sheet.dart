import 'package:material_ui/material_ui.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/features/groups/presentation/widgets/person_avatar.dart';
import '../../domain/entities/room_extras.dart';
import '../bloc/watch_cubit.dart';

/// Room creator only: what the other members may do — playback, add videos,
/// edit / delete videos and the general subtitle. "All members" first (a
/// change there applies to every member), then each member with their own
/// switches. Save sends everything; the server tells the room at once.
Future<void> showPermissionsSheet(BuildContext context, WatchCubit cubit) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _PermissionsSheet(cubit: cubit),
  );
}

/// The switches in display order with their short labels.
const _actions = <(RoomAction, IconData, String)>[
  (RoomAction.control, Icons.play_circle_outline_rounded, TranslationKeys.roomPrivControl),
  (RoomAction.add, Icons.video_call_outlined, TranslationKeys.roomPrivAdd),
  (RoomAction.edit, Icons.edit_outlined, TranslationKeys.roomPrivEdit),
  (RoomAction.subtitles, Icons.subtitles_outlined, TranslationKeys.roomPrivSubtitles),
  (RoomAction.delete, Icons.delete_outline_rounded, TranslationKeys.deleteRoom),
  (RoomAction.transfer, Icons.move_up_rounded, TranslationKeys.roomTransfer),
];

class _PermissionsSheet extends StatefulWidget {
  const _PermissionsSheet({required this.cubit});

  final WatchCubit cubit;

  @override
  State<_PermissionsSheet> createState() => _PermissionsSheetState();
}

class _PermissionsSheetState extends State<_PermissionsSheet> {
  bool _loading = true;

  /// True once the privileges arrived (Save needs them).
  bool _loaded = false;
  bool _busy = false;

  /// Last error (translation key), shown inside the sheet.
  String? _error;
  RoomActionSet _all = const RoomActionSet();
  List<RoomPermissionMember> _members = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await widget.cubit.loadPermissions();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = res.error;
      final data = res.data;
      if (data != null) {
        _loaded = true;
        _all = data.all;
        _members = data.members;
      }
    });
  }

  /// "All members": the change applies to every member too.
  void _setAll(RoomAction action, bool on) {
    setState(() {
      _all = _all.withAction(action, on);
      _members = [
        for (final m in _members) m.copyWith(permissions: m.permissions.withAction(action, on)),
      ];
    });
  }

  void _setMember(int index, RoomAction action, bool on) {
    setState(() {
      final m = _members[index];
      _members = [..._members]..[index] = m.copyWith(permissions: m.permissions.withAction(action, on));
    });
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.cubit.savePermissions(_all, {
      for (final m in _members) m.id: m.permissions,
    });
    if (!mounted) return;
    if (error == null) {
      context.showSnack(context.tr(TranslationKeys.roomPrivilegesSaved));
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.tr(TranslationKeys.roomPrivileges),
                      style: context.text.titleMedium,
                    ),
                  ),
                  if (_busy)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                child: Text(
                  context.tr(_error!),
                  style: context.text.bodySmall?.copyWith(color: context.colors.error),
                ),
              ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (!_loaded)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(context.tr(TranslationKeys.retry)),
                  ),
                ),
              )
            else ...[
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  children: [
                    _Block(
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: context.colors.primary.withValues(alpha: 0.14),
                        child: Icon(Icons.groups_outlined, size: 18, color: context.colors.primary),
                      ),
                      title: context.tr(TranslationKeys.roomPrivilegesAll),
                      subtitle: context.tr(TranslationKeys.roomPrivilegesAllHint),
                      set: _all,
                      enabled: !_busy,
                      onChanged: _setAll,
                    ),
                    if (_members.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                        child: Text(
                          context.tr(TranslationKeys.roomPrivilegesNoMembers),
                          style: context.text.bodyMedium?.copyWith(
                            color: context.colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    for (var i = 0; i < _members.length; i++)
                      _Block(
                        leading: PersonAvatar(
                          name: _members[i].name.isEmpty ? '?' : _members[i].name,
                          url: _members[i].avatarUrl,
                          size: 32,
                        ),
                        title: _members[i].name,
                        set: _members[i].permissions,
                        enabled: !_busy,
                        onChanged: (a, on) => _setMember(i, a, on),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: FilledButton(
                  onPressed: _busy ? null : _save,
                  child: Text(context.tr(TranslationKeys.save)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One card: avatar + name, then the four switches.
class _Block extends StatelessWidget {
  const _Block({
    required this.leading,
    required this.title,
    this.subtitle,
    required this.set,
    required this.enabled,
    required this.onChanged,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final RoomActionSet set;
  final bool enabled;
  final void Function(RoomAction action, bool on) onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 4, 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              leading,
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleSmall,
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: context.text.bodySmall?.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final (action, icon, label) in _actions)
            SwitchListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              contentPadding: const EdgeInsetsDirectional.only(start: 4, end: 4),
              secondary: Icon(icon, size: 20),
              title: Text(context.tr(label)),
              value: set.can(action),
              onChanged: enabled ? (on) => onChanged(action, on) : null,
            ),
        ],
      ),
    );
  }
}
