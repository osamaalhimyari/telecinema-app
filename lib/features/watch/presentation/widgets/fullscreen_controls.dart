import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/injections/injection.dart' show sl;
import '/logic/storage/key_value_storage.dart';
import '../bloc/voice/voice_cubit.dart';
import '../bloc/voice/voice_state.dart';
import '../bloc/watch_cubit.dart';
import '../bloc/watch_state.dart';
import 'episodes_sheet.dart';

/// Tap-to-talk push-to-talk button for the fullscreen overlay (compact, dark).
///
/// Tapping opens the mic and streams your voice live to the room (live talk,
/// heard as you speak); tapping again closes it.
class FullscreenVoiceButton extends StatelessWidget {
  const FullscreenVoiceButton({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<VoiceCubit, VoiceState>(
      listenWhen: (a, b) => !a.permissionDenied && b.permissionDenied,
      listener: (context, _) => context.showSnack(context.tr(TranslationKeys.micPermissionDenied)),
      buildWhen: (a, b) => a.micActive != b.micActive,
      builder: (context, state) {
        final cubit = context.read<VoiceCubit>();
        final active = state.micActive;
        return Tooltip(
          message: context.tr(TranslationKeys.tapToTalk),
          child: GestureDetector(
            onTap: () => cubit.state.micActive ? cubit.stopTalking() : cubit.startTalking(),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: active ? context.colors.primary.withValues(alpha: 0.9) : Colors.black.withValues(alpha: 0.45),
                shape: BoxShape.circle,
              ),
              child: Icon(
                active ? Icons.mic_rounded : Icons.mic_none_rounded,
                size: 20,
                color: Colors.white,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The title in the fullscreen pill: the room, then the episode now playing
/// with its number and its IMDb name apart: `Breaking Bad · S1E1 · (Pilot)`.
/// Only the room's name when there is no episode.
String fullscreenTitle(String room, String? episode) {
  final r = room.trim();
  final e = episode?.trim() ?? '';
  if (e.isEmpty || e == r) return r;
  // `S1E1 (Pilot)` → `S1E1 · (Pilot)`; any other title is shown as it is.
  final m = RegExp(r'^((?:S\d+)?E\d+)\s+(\(.+\))$').firstMatch(e);
  final ep = m == null ? e : '${m[1]} · ${m[2]}';
  return r.isEmpty ? ep : '$r · $ep';
}

/// Live viewer count over the fullscreen video, with the room name beside it
/// (the fullscreen view has no app bar to carry the title). It shares the
/// player's controls-visibility flag, so it fades in and out together with the
/// playback controls. Tapping the pill opens the episodes list in a series
/// room; elsewhere it shows the full room name in a snackbar —
/// useful when a long name is ellipsized — and it only accepts taps while the
/// controls are visible, so a tap on the hidden pill still reaches the video to
/// toggle them.
class FullscreenViewerCount extends StatelessWidget {
  const FullscreenViewerCount({super.key, required this.visibility});

  final ValueListenable<bool> visibility;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: visibility,
      builder: (context, visible, child) => IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: child,
        ),
      ),
      child: BlocBuilder<WatchCubit, WatchState>(
        buildWhen: (a, b) =>
            a.viewerCount != b.viewerCount || a.room != b.room || a.episodes != b.episodes,
        builder: (context, state) {
          final name = fullscreenTitle(
            state.room?.name ?? '',
            state.videoNameLabel,
          );
          final series = state.room?.isSeries ?? false;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            // A series room: the pill opens the episodes list. Otherwise it
            // shows the full name (a long one is cut short in the pill).
            onTap: series
                ? () => showEpisodesSheet(context, context.read<WatchCubit>())
                : (name.isEmpty ? null : () => context.showSnack(name)),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.visibility_rounded, color: Colors.white, size: 15),
                  const SizedBox(width: 6),
                  Text(
                    '${state.viewerCount} ${context.tr(TranslationKeys.watching)}',
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                  if (name.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      width: 3,
                      height: 3,
                      decoration: const BoxDecoration(
                        color: Colors.white54,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Flexible so a long name shrinks/ellipsizes before the Row
                    // can overflow on a narrow landscape (or large text scale);
                    // capped at 360px when there is ample room.
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Shows who is currently talking, over the fullscreen video.
class FullscreenSpeakingIndicator extends StatelessWidget {
  const FullscreenSpeakingIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<VoiceCubit, VoiceState>(
      buildWhen: (a, b) => a.speakers != b.speakers,
      builder: (context, state) {
        if (state.speakers.isEmpty) return const SizedBox.shrink();
        final names = state.speakers.values.where((n) => n.isNotEmpty).join(', ');
        final label = names.isEmpty
            ? context.tr(TranslationKeys.speaking)
            : '$names ${context.tr(TranslationKeys.speaking)}';
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.mic_rounded, color: context.semantic.success, size: 16),
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 13)),
            ],
          ),
        );
      },
    );
  }
}

/// Who is talking, as a small dot at the bottom of the video that is always
/// there: grey when nobody talks, green while someone does. Tapping it shows or
/// hides the names beside it; the choice is kept on this phone.
class SpeakingDot extends StatelessWidget {
  const SpeakingDot({super.key});

  static const _storageKey = 'speaking_names_shown';

  /// Shared by the room and the fullscreen view, read once from storage.
  static final ValueNotifier<bool> _shown = ValueNotifier<bool>(
    sl<KeyValueStorage>().getBool(_storageKey) ?? true,
  );

  void _toggle() {
    _shown.value = !_shown.value;
    sl<KeyValueStorage>().setBool(_storageKey, _shown.value);
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<VoiceCubit, VoiceState>(
      buildWhen: (a, b) => a.speakers != b.speakers,
      builder: (context, state) => ValueListenableBuilder<bool>(
        valueListenable: _shown,
        builder: (context, shown, _) {
          final talking = state.speakers.isNotEmpty;
          final names = state.speakers.values.where((n) => n.isNotEmpty).join(', ');
          final label = names.isEmpty
              ? context.tr(TranslationKeys.speaking)
              : '$names ${context.tr(TranslationKeys.speaking)}';
          final dot = Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: talking ? context.semantic.success : Colors.white54,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.black45),
            ),
          );
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggle,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: AnimatedSize(
                duration: const Duration(milliseconds: 150),
                child: shown && talking
                    ? Container(
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(context).width * 0.7,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            dot,
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      )
                    : dot,
              ),
            ),
          );
        },
      ),
    );
  }
}
