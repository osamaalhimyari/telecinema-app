import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/features/ai/presentation/moby_everywhere.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/features/memes/presentation/bloc/meme_board_cubit.dart';
import '../bloc/draw_mode/draw_mode_cubit.dart';
import '../bloc/voice/voice_cubit.dart';
import '../bloc/voice_playback/voice_playback_cubit.dart';
import '../bloc/watch_cubit.dart';
import '../bloc/watch_state.dart';
import '../pages/fullscreen_player_page.dart';
import 'external_player_view.dart';
import 'empty_room_gate.dart';
import 'local_file_gate.dart';
import 'subtitle/subtitle_overlay.dart';
import 'video_surface.dart';
import '../bloc/chat_divider/chat_divider_cubit.dart';
import '../bloc/camera/camera_cubit.dart';

/// The 16:9 stage at the top of a room. For file rooms it shows the
/// [VideoSurface] (sync-aware video + controls, with a fullscreen toggle); for
/// embed rooms it shows the WebView plus the subtitle overlay.
class PlayerStage extends StatelessWidget {
  const PlayerStage({super.key});

  @override
  Widget build(BuildContext context) {
    // Fills whatever box the parent gives it (the room sizes this to ~half the
    // screen in portrait); the video is letterboxed to its real aspect ratio
    // inside [VideoSurface].
    return ColoredBox(
      color: Colors.black,
      child: BlocBuilder<WatchCubit, WatchState>(
        // Rebuild only when the *source/readiness* changes — not on every
        // position tick. The slider/controls live in VideoSurface, which has
        // its own (scoped) subscription.
        buildWhen: (a, b) =>
            a.isExternal != b.isExternal ||
            a.videoReady != b.videoReady ||
            a.videoError != b.videoError ||
            a.preparingTorrent != b.preparingTorrent ||
            a.externalUrl != b.externalUrl ||
            a.subtitleUrl != b.subtitleUrl ||
            a.subtitleSettings != b.subtitleSettings ||
            a.subtitleLook != b.subtitleLook ||
            a.resyncTick != b.resyncTick ||
            a.lastSync != b.lastSync ||
            a.needsLocalFile != b.needsLocalFile ||
            a.importingLocal != b.importingLocal ||
            a.room?.roomType != b.room?.roomType,
        builder: (context, state) {
          if (state.isExternal) return _external(context, state);
          return _file(context, state);
        },
      ),
    );
  }

  Widget _external(BuildContext context, WatchState state) {
    final url = state.externalUrl;
    if (url == null || url.isEmpty) return _message(context, TranslationKeys.videoUnavailable);
    return Stack(
      fit: StackFit.expand,
      children: [
        ExternalPlayerView(url: url, resyncTick: state.resyncTick),
        if (state.subtitleUrl != null && !state.subtitleLook.hidden)
          SubtitleOverlay(
            subtitleUrl: state.subtitleUrl!,
            lastSync: state.lastSync,
            settings: state.subtitleSettings,
            look: state.subtitleLook,
          ),
      ],
    );
  }

  Widget _file(BuildContext context, WatchState state) {
    // No video yet: the host adds one; everyone else waits.
    if (state.room?.roomType.isEmpty ?? false) return const EmptyRoomGate();
    // A local room with no on-device copy yet: prompt this viewer to supply
    // their own file (or stream online). Checked before the readiness/error
    // states since there is no player to show until a source is chosen.
    if (state.needsLocalFile || state.importingLocal) {
      return const LocalFileGate();
    }
    if (state.videoError) {
      return _message(
        context,
        TranslationKeys.videoUnavailable,
        onRetry: () => context.read<WatchCubit>().retryVideo(),
      );
    }
    if (state.preparingTorrent) return _loading(context, TranslationKeys.preparingTorrent);
    if (!state.videoReady || context.read<WatchCubit>().videoController == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return VideoSurface(
      fullscreen: false,
      onToggleFullscreen: () => _openFullscreen(context),
    );
  }

  Widget _loading(BuildContext context, String key) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 12),
          Text(context.tr(key), style: const TextStyle(color: Colors.white70)),
        ],
      ),
    );
  }

  /// Pushes the fullscreen view, handing it the *same* [WatchCubit] so playback
  /// keeps running in sync. `BlocProvider.value` does not close the cubit when
  /// the route is popped — the room page still owns it.
  void _openFullscreen(BuildContext context) {
    // Hand the fullscreen route the same cubits so playback stays in sync, the
    // push-to-talk mic keeps working and the draw-mode/pen choice carries over.
    // `.value` won't dispose them on pop.
    final watch = context.read<WatchCubit>();
    final voice = context.read<VoiceCubit>();
    final draw = context.read<DrawModeCubit>();
    final playback = context.read<VoicePlaybackCubit>();
    // The soundboard is room-scoped, so it has to travel with the route too —
    // otherwise the fullscreen view has no board to press. (MemeLibraryCubit is
    // an app-root singleton and is already in scope on any pushed route.)
    final memes = context.read<MemeBoardCubit>();
    // The room's cameras and layout carry over to the horizontal view.
    final cameras = context.read<CameraCubit>();
    final divider = context.read<ChatDividerCubit>();
    Navigator.of(context).push(
      MaterialPageRoute(
        // Named so Moby's floating button stays off the fullscreen video.
        settings: const RouteSettings(name: mobyFullscreenRoute),
        builder: (_) => MultiBlocProvider(
          providers: [
            BlocProvider<WatchCubit>.value(value: watch),
            BlocProvider<VoiceCubit>.value(value: voice),
            BlocProvider<DrawModeCubit>.value(value: draw),
            BlocProvider<VoicePlaybackCubit>.value(value: playback),
            BlocProvider<MemeBoardCubit>.value(value: memes),
            BlocProvider<CameraCubit>.value(value: cameras),
            BlocProvider<ChatDividerCubit>.value(value: divider),
          ],
          child: const FullscreenPlayerPage(),
        ),
      ),
    );
  }

  Widget _message(BuildContext context, String key, {VoidCallback? onRetry}) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.videocam_off_rounded, color: Colors.white54, size: 40),
          const SizedBox(height: 8),
          Text(context.tr(key), style: const TextStyle(color: Colors.white70)),
          if (onRetry != null) ...[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(context.tr(TranslationKeys.retry)),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white54),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
