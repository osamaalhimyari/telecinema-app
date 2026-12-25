import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../bloc/voice/voice_cubit.dart';
import '../bloc/voice/voice_state.dart';

/// Tap-to-talk control (a small mic icon). Tap once to open the mic — the room hears you live as
/// you speak (live talk); tap again to close it.
class VoiceButton extends StatelessWidget {
  const VoiceButton({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<VoiceCubit, VoiceState>(
      listenWhen: (a, b) => !a.permissionDenied && b.permissionDenied,
      listener: (context, _) =>
          context.showSnack(context.tr(TranslationKeys.micPermissionDenied)),
      builder: (context, state) {
        final cubit = context.read<VoiceCubit>();
        final active = state.micActive;
        // A small round mic button, the same size as the camera button.
        return IconButton(
          tooltip: context.tr(TranslationKeys.tapToTalk),
          onPressed: () =>
              cubit.state.micActive ? cubit.stopTalking() : cubit.startTalking(),
          style: active
              ? IconButton.styleFrom(backgroundColor: context.colors.primary)
              : null,
          color: active ? context.colors.onPrimary : null,
          icon: Icon(active ? Icons.mic_rounded : Icons.mic_none_rounded),
        );
      },
    );
  }
}
