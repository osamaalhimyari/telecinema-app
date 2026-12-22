import 'package:material_ui/material_ui.dart';

import '/core/extensions/context_extensions.dart';
import '../../domain/entities/sound_meme.dart';

/// One pad on the soundboard.
///
/// Tuned for stutter-tapping: it reacts on **press down** rather than on tap-up,
/// and every press restarts its own flash animation, so hammering a pad looks
/// the way it sounds. There is no debounce — swallowing rapid presses would
/// defeat the point.
class MemePad extends StatefulWidget {
  const MemePad({
    super.key,
    required this.meme,
    required this.onPressed,
    this.downloading = false,
    this.cached = true,
  });

  final SoundMeme meme;
  final VoidCallback onPressed;

  /// The audio is being fetched — the pad still works, it just may lag on the
  /// first press.
  final bool downloading;

  /// The audio is on this device, so a press fires with no network at all.
  final bool cached;

  @override
  State<MemePad> createState() => _MemePadState();
}

class _MemePadState extends State<MemePad> with SingleTickerProviderStateMixin {
  late final AnimationController _flash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1, // start settled
  );

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  void _press() {
    // forward(from: 0) — not forward() — so a re-press mid-flash restarts the
    // animation instead of being ignored while it is already running.
    _flash.forward(from: 0);
    widget.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      // Fire on press-down: waiting for tap-up adds a delay you can hear.
      onTapDown: (_) => _press(),
      child: AnimatedBuilder(
        animation: _flash,
        builder: (context, child) {
          // 0 → fully lit, 1 → resting.
          final t = Curves.easeOut.transform(_flash.value);
          return Container(
            decoration: BoxDecoration(
              color: Color.lerp(
                context.colors.primary,
                context.colors.surfaceContainerHighest,
                t,
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Color.lerp(
                  context.colors.primary,
                  context.colors.outlineVariant,
                  t,
                )!,
                width: 1.5,
              ),
            ),
            child: child,
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.downloading)
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  widget.cached
                      ? Icons.volume_up_rounded
                      : Icons.cloud_download_outlined,
                  size: 24,
                  color: context.colors.onSurfaceVariant,
                ),
              const SizedBox(height: 8),
              Text(
                widget.meme.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: context.text.labelMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                widget.meme.durationLabel,
                style: context.text.labelSmall?.copyWith(color: context.colors.outline),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
