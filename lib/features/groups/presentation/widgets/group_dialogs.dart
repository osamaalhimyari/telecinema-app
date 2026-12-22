import 'package:material_ui/material_ui.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../../domain/entities/group.dart';

/// Asks for a group name (create / rename). Returns the trimmed name or null.
Future<String?> showGroupNameDialog(
  BuildContext context, {
  required String title,
  String initial = '',
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) {
      void submit() {
        final v = controller.text.trim();
        if (v.isNotEmpty) Navigator.of(ctx).pop(v);
      }

      return AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 60,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => submit(),
          decoration: InputDecoration(hintText: ctx.tr(TranslationKeys.groupNameHint)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(ctx.tr(TranslationKeys.cancel)),
          ),
          FilledButton(onPressed: submit, child: Text(ctx.tr(TranslationKeys.save))),
        ],
      );
    },
  );
}

/// Asks for an invite code or link. Returns the raw input or null.
Future<String?> showJoinGroupDialog(BuildContext context) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) {
      void submit() {
        final v = controller.text.trim();
        if (v.isNotEmpty) Navigator.of(ctx).pop(v);
      }

      return AlertDialog(
        title: Text(ctx.tr(TranslationKeys.joinGroup)),
        content: TextField(
          controller: controller,
          autofocus: true,
          autocorrect: false,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => submit(),
          decoration: InputDecoration(hintText: ctx.tr(TranslationKeys.inviteCodeHint)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(ctx.tr(TranslationKeys.cancel)),
          ),
          FilledButton(onPressed: submit, child: Text(ctx.tr(TranslationKeys.join))),
        ],
      );
    },
  );
}

/// Yes/no confirmation; returns true when confirmed.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(ctx.tr(TranslationKeys.cancel)),
        ),
        FilledButton(
          style: destructive ? FilledButton.styleFrom(backgroundColor: ctx.colors.error) : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Picks one group from [groups] (e.g. "Move to group"). Returns its id.
Future<int?> showGroupPickerSheet(
  BuildContext context, {
  required String title,
  required List<Group> groups,
}) {
  return showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(title, style: ctx.text.titleMedium),
          ),
          if (groups.isEmpty)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(ctx.tr(TranslationKeys.noOtherGroups)),
            ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final g in groups)
                  ListTile(
                    leading: const Icon(Icons.groups_2_outlined),
                    title: Text(g.name),
                    onTap: () => Navigator.of(ctx).pop(g.id),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}
