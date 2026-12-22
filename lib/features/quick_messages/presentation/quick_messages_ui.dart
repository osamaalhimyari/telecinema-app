import 'package:material_ui/material_ui.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/injections/injection.dart';
import '../data/quick_messages_store.dart';

/// The chat composer's quick-messages button.
///
/// Tap opens the saved messages — pressing one sends it through [onSend].
/// Long-press opens the editor (add / edit / delete). With nothing saved yet,
/// a tap goes straight to the editor.
class QuickMessagesButton extends StatelessWidget {
  const QuickMessagesButton({super.key, required this.onSend, this.dark = false});

  final ValueChanged<String> onSend;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final store = sl<QuickMessagesStore>();
    return Tooltip(
      message: context.tr(TranslationKeys.quickMessages),
      child: InkResponse(
        radius: 22,
        onTap: () async {
          if (store.items.isEmpty) {
            await showQuickMessagesEditor(context);
            return;
          }
          final text = await _pick(context, store);
          if (text != null) onSend(text);
        },
        onLongPress: () => showQuickMessagesEditor(context),
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(
            Icons.bolt_rounded,
            color: dark ? Colors.white : context.colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  /// The saved messages as a sheet: tap returns the message to send;
  /// long-press opens the editor on that message.
  Future<String?> _pick(BuildContext context, QuickMessagesStore store) {
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.6,
          ),
          child: ListenableBuilder(
            listenable: store,
            builder: (ctx, _) {
              final items = store.items;
              return ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    dense: true,
                    title: Text(
                      ctx.tr(TranslationKeys.quickMessages),
                      style: ctx.text.titleMedium,
                    ),
                    trailing: IconButton(
                      tooltip: ctx.tr(TranslationKeys.edit),
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => showQuickMessagesEditor(ctx),
                    ),
                  ),
                  for (var i = 0; i < items.length; i++)
                    ListTile(
                      title: Text(
                        items[i],
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => Navigator.of(ctx).pop(items[i]),
                      onLongPress: () =>
                          showQuickMessagesEditor(ctx, editIndex: i),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The quick-messages editor: add a message, edit or delete saved ones, then
/// OK. Opened from the composer button (long-press) and from Settings.
/// [editIndex] starts with that message's edit dialog open.
Future<void> showQuickMessagesEditor(
  BuildContext context, {
  int? editIndex,
}) async {
  final store = sl<QuickMessagesStore>();
  if (editIndex != null) {
    await _editOne(context, store, editIndex);
    if (!context.mounted) return;
  }
  await showDialog<void>(
    context: context,
    builder: (_) => _EditorDialog(store: store),
  );
}

/// Edits (or, through the delete button, removes) one saved message.
Future<void> _editOne(
  BuildContext context,
  QuickMessagesStore store,
  int index,
) async {
  if (index < 0 || index >= store.items.length) return;
  final controller = TextEditingController(text: store.items[index]);
  final action = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(ctx.tr(TranslationKeys.edit)),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: QuickMessagesStore.maxLength,
        minLines: 1,
        maxLines: 3,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => Navigator.of(ctx).pop('save'),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: ctx.colors.error),
          onPressed: () => Navigator.of(ctx).pop('delete'),
          child: Text(ctx.tr(TranslationKeys.delete)),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(ctx.tr(TranslationKeys.cancel)),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop('save'),
          child: Text(ctx.tr(TranslationKeys.save)),
        ),
      ],
    ),
  );
  final text = controller.text;
  // Let the dialog's exit animation finish before its controller goes away.
  WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
  if (action == 'delete') {
    store.removeAt(index);
  } else if (action == 'save') {
    store.update(index, text);
  }
}

class _EditorDialog extends StatefulWidget {
  const _EditorDialog({required this.store});
  final QuickMessagesStore store;

  @override
  State<_EditorDialog> createState() => _EditorDialogState();
}

class _EditorDialogState extends State<_EditorDialog> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _add() {
    if (_input.text.trim().isEmpty) return;
    widget.store.add(_input.text);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return AlertDialog(
      title: Text(context.tr(TranslationKeys.quickMessages)),
      contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    maxLength: QuickMessagesStore.maxLength,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _add(),
                    decoration: InputDecoration(
                      isDense: true,
                      counterText: '',
                      hintText: context.tr(TranslationKeys.quickNew),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: context.tr(TranslationKeys.add),
                  onPressed: _add,
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListenableBuilder(
                listenable: store,
                builder: (context, _) {
                  final items = store.items;
                  if (items.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        context.tr(TranslationKeys.quickEmpty),
                        style: context.text.bodyMedium?.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(items[i]),
                      onLongPress: () => _editOne(context, store, i),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: context.tr(TranslationKeys.edit),
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => _editOne(context, store, i),
                          ),
                          IconButton(
                            tooltip: context.tr(TranslationKeys.delete),
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              color: context.colors.error,
                            ),
                            onPressed: () => store.removeAt(i),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr(TranslationKeys.ok)),
        ),
      ],
    );
  }
}
