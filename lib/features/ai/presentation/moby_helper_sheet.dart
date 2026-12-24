import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/injections/injection.dart';
import '../domain/moby.dart';
import '../domain/moby_actions.dart';
import 'moby_face.dart';
import 'moby_helper_cubit.dart';

/// What the button of an offered [action] says, e.g. `Open Downloads`.
String mobyActionLabel(BuildContext context, MobyAction action) {
  String open(String nameKey) =>
      context.tr(TranslationKeys.mobyActOpen).replaceAll('{name}', context.tr(nameKey));
  String withValue(String key) => context.tr(key).replaceAll('{value}', action.value ?? '');
  return switch (action.id) {
    MobyActionId.openDownloads => open(TranslationKeys.socialDownloads),
    MobyActionId.openSettings => open(TranslationKeys.settings),
    MobyActionId.openPublicGroups => open(TranslationKeys.publicGroups),
    MobyActionId.openFavorites => open(TranslationKeys.favoritesTab),
    MobyActionId.openBrowse => open(TranslationKeys.browseTab),
    MobyActionId.openLiveTv => open(TranslationKeys.tvTitle),
    MobyActionId.openJoinGroup => context.tr(TranslationKeys.joinGroup),
    MobyActionId.searchBrowse => withValue(TranslationKeys.mobyActSearch),
    MobyActionId.createGroup => withValue(TranslationKeys.mobyActCreateGroup),
    MobyActionId.downloadLink => context.tr(TranslationKeys.mobyActDownload),
    MobyActionId.takeEveryone => context.tr(TranslationKeys.roomTransfer),
  };
}

/// The Moby helper: ask where something is or what to do, read the answer,
/// and tap the offered action if there is one. Closes with that action (the
/// caller runs it) or with null.
class MobyHelperSheet extends StatefulWidget {
  const MobyHelperSheet({super.key, this.moby, this.pageContext});

  /// For tests; the app's own Moby otherwise.
  final Moby? moby;

  /// Reads the page the helper was opened on.
  final MobyContext Function()? pageContext;

  static Future<MobyAction?> show(BuildContext context, {Moby? moby, MobyContext Function()? pageContext}) =>
      showModalBottomSheet<MobyAction>(
        context: context,
        isScrollControlled: true,
        builder: (_) => MobyHelperSheet(moby: moby, pageContext: pageContext),
      );

  @override
  State<MobyHelperSheet> createState() => _MobyHelperSheetState();
}

class _MobyHelperSheetState extends State<MobyHelperSheet> {
  late final _cubit = MobyHelperCubit(widget.moby ?? sl<Moby>(), context: widget.pageContext);
  final _question = TextEditingController();

  @override
  void dispose() {
    _question.dispose();
    _cubit.close();
    super.dispose();
  }

  void _ask() {
    FocusScope.of(context).unfocus();
    _cubit.ask(_question.text);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: 20, right: 20, top: 8, bottom: MediaQuery.of(context).viewInsets.bottom + 24),
      child: SingleChildScrollView(
        child: BlocBuilder<MobyHelperCubit, MobyHelperState>(
          bloc: _cubit,
          builder: (context, state) {
            final asking = state.status == MobyHelperStatus.asking;
            final action = state.action;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    MobyFace(
                      size: 44,
                      mood: switch (state.status) {
                        MobyHelperStatus.asking => MobyMood.thinking,
                        MobyHelperStatus.answered => MobyMood.happy,
                        MobyHelperStatus.failed => MobyMood.sad,
                        _ => MobyMood.listening,
                      },
                    ),
                    const SizedBox(width: 10),
                    Text(context.tr(TranslationKeys.mobyHelper), style: context.text.titleLarge),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _question,
                  autofocus: true,
                  // Text keyboard, so the action key sends instead of adding a line.
                  keyboardType: TextInputType.text,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: Moby.maxPromptChars,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _ask(),
                  decoration: InputDecoration(
                    hintText: context.tr(TranslationKeys.mobyHelperHint),
                    counterText: '',
                    suffixIcon: asking
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                          )
                        : IconButton(
                            tooltip: context.tr(TranslationKeys.mobyHelper),
                            icon: const Icon(Icons.send_rounded),
                            onPressed: _ask,
                          ),
                  ),
                ),
                if (state.status == MobyHelperStatus.failed) ...[
                  const SizedBox(height: 12),
                  Text(
                    context.tr(state.errorKey ?? TranslationKeys.aiFailed),
                    style: context.text.bodyMedium?.copyWith(color: context.colors.error),
                  ),
                ],
                if (state.text != null) ...[
                  const SizedBox(height: 12),
                  SelectableText(state.text!, style: context.text.bodyLarge),
                ],
                if (action != null) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonal(
                      onPressed: () => Navigator.of(context).pop(action),
                      child: Text(mobyActionLabel(context, action), maxLines: 2, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
