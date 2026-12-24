import 'package:material_ui/material_ui.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/features/ai/presentation/moby_face.dart';

/// Puts `@moby ` at the start of [text] unless the message already calls it.
String withMobyCall(String text) =>
    RegExp(r'(^|\s)@moby\b', caseSensitive: false).hasMatch(text) ? text : '@moby ${text.trimLeft()}';

/// The small Moby button beside the chat box: it writes `@moby ` in the box
/// and opens the keyboard, so the next thing typed is a question to Moby.
class MobyCallButton extends StatelessWidget {
  const MobyCallButton({super.key, required this.input, this.focus});

  final TextEditingController input;
  final FocusNode? focus;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: context.tr(TranslationKeys.mobyCall),
      visualDensity: VisualDensity.compact,
      onPressed: () {
        final text = withMobyCall(input.text);
        input.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
        focus?.requestFocus();
      },
      icon: const MobyFace(size: 24),
    );
  }
}
