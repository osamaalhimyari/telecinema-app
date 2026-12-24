import 'dart:async';
import 'dart:typed_data';

import '/features/event_theme/event_effects.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:simple_pip_mode/actions/pip_action.dart';
import 'package:simple_pip_mode/actions/pip_actions_layout.dart';
import 'package:simple_pip_mode/pip_widget.dart';
import 'package:simple_pip_mode/simple_pip.dart';

import '/core/config/app_config.dart';
import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/services/foreground_service_controller.dart';
import '/core/shared/name_dialog.dart';
import '/core/shared/status_view.dart';
import '/features/ai/presentation/moby_helper.dart';
import '/features/ai/presentation/moby_screen.dart';
import '/features/cache/presentation/widgets/download_button.dart';
import '/features/emojis/presentation/bloc/emoji_catalog_cubit.dart';
import '/features/groups/domain/entities/group.dart';
import '/features/groups/presentation/bloc/groups_cubit.dart';
import '/features/groups/presentation/widgets/group_dialogs.dart';
import '/features/memes/presentation/bloc/meme_board_cubit.dart';
import '/features/memes/presentation/bloc/meme_library_cubit.dart';
import '/features/memes/presentation/widgets/meme_board_button.dart';
import '/features/push/presentation/invite_sheet.dart';
import '/features/rooms/domain/entities/room.dart';
import '/features/rooms/domain/usecases/get_rooms_usecase.dart';
import '/features/rooms/domain/entities/room_type.dart';
import '/features/rooms/presentation/widgets/share_copy_sheet.dart';
import '/injections/injection.dart';
import '/logic/auth/auth_cubit.dart';
import '/logic/identity/identity_cubit.dart';
import '/logic/socket/socket_status_indicator.dart';
import '/logic/storage/key_value_storage.dart';
import '/routes/routes_names.dart';
import '../bloc/chat_divider/chat_divider_cubit.dart';
import '../bloc/chat_divider/chat_divider_state.dart';
import '../bloc/draw_mode/draw_mode_cubit.dart';
import '../bloc/voice/voice_cubit.dart';
import '../bloc/voice_playback/voice_playback_cubit.dart';
import '../bloc/watch_cubit.dart';
import '../bloc/watch_state.dart';
import '../../domain/entities/room_extras.dart' show RoomAction;
import '../widgets/moby_room_info.dart';
import '../widgets/bookmark_button.dart';
import '../widgets/chat_panel.dart';
import '../widgets/controls_lock_button.dart';
import '../widgets/draw_toggle_button.dart';
import '../widgets/drawing_canvas.dart';
import '../widgets/drawing_overlay.dart';
import '../widgets/episodes_sheet.dart';
import '../widgets/floating_chat_overlay.dart';
import '../widgets/floating_reactions.dart';
import '../widgets/fullscreen_controls.dart' show SpeakingDot;
import '../widgets/hand_widgets.dart';
import '../widgets/permissions_sheet.dart';
import '../widgets/player_stage.dart';
import '../widgets/presence_notices.dart';
import '../widgets/reaction_bar.dart';
import '../widgets/ready_check_widgets.dart';
import '../widgets/resume_prompt.dart';
import '../widgets/schedule_widgets.dart';
import '../widgets/subtitle/subtitle_settings_sheet.dart';
import '../widgets/unlock_overlay.dart';
import '../widgets/viewers_panel.dart';
import '../widgets/voice_button.dart';
import '../widgets/wait_banner.dart';
import '../widgets/room_key_shortcuts.dart';
import '../widgets/camera_widgets.dart';
import '../bloc/camera/camera_cubit.dart';

/// The synchronized room: video/embed stage, chat, presence, reactions and
/// push-to-talk. Reachable from the grid (with the [Room] passed via `extra`)
/// or by deep link (fetched from the slug).
class RoomPage extends StatelessWidget {
  const RoomPage({super.key, required this.slug, this.initialRoom});

  final String slug;
  final Room? initialRoom;

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<WatchCubit>(
          create: (_) => sl<WatchCubit>()..init(room: initialRoom, slug: slug),
        ),
        BlocProvider<VoiceCubit>(create: (_) => sl<VoiceCubit>()),
        // Room cameras (separate from the voice); off when the room closes.
        // Eager: the list of cameras arrives as soon as the room is joined.
        BlocProvider<CameraCubit>(lazy: false, create: (_) => sl<CameraCubit>()),
        // Room-scoped soundboard: pressing a pad fires the clip on every device
        // here. Closed with the room, which stops any clip still sounding.
        BlocProvider<MemeBoardCubit>(create: (_) => sl<MemeBoardCubit>()),
        BlocProvider<DrawModeCubit>(create: (_) => DrawModeCubit()),
        BlocProvider<ChatDividerCubit>(create: (_) => ChatDividerCubit()),
        // Shared chat voice-message player (one clip plays at a time).
        BlocProvider<VoicePlaybackCubit>(create: (_) => VoicePlaybackCubit()),
      ],
      child: const _RoomView(),
    );
  }
}

class _RoomView extends StatefulWidget {
  const _RoomView();

  @override
  State<_RoomView> createState() => _RoomViewState();
}

class _RoomViewState extends State<_RoomView> {
  StreamSubscription<void>? _throttleSub;
  StreamSubscription<void>? _deniedSub;
  StreamSubscription<bool>? _readyDoneSub;
  StreamSubscription<String>? _noticeSub;
  StreamSubscription<String?>? _roomNameSub;

  /// What this room tells Moby when the user asks (kept to remove it on close).
  late final MobyPageInfo Function() _mobyInfo;

  @override
  void initState() {
    super.initState();
    // Keep the video, voice and calls going with the screen locked: a
    // foreground service ("In room: <name>") while this room is open.
    final watch = context.read<WatchCubit>();
    // Moby (room menu → Ask Moby) reads this when asked about the room.
    _mobyInfo = () => mobyRoomInfo(watch);
    sl<MobyScreen>().show(RoutesNames.room, _mobyInfo);
    _reportRoom(watch.state.room?.name);
    _roomNameSub = watch.stream.map((s) => s.room?.name).distinct().listen(_reportRoom);
    // `chat_throttled` → tell the sender to slow down.
    _throttleSub = context.read<WatchCubit>().chatThrottled.listen((_) {
      if (mounted) context.showSnack(context.tr(TranslationKeys.chatThrottled));
    });
    // Host-only room: a playback command was refused for this viewer.
    _deniedSub = context.read<WatchCubit>().controlDenied.listen((_) {
      if (!mounted) return;
      context.showSnack(context.tr(TranslationKeys.roomHostOnlyLocked));
    });
    // Episode added by link finished / failed, and similar one-off messages.
    _noticeSub = context.read<WatchCubit>().notices.listen((key) {
      if (mounted) context.showSnack(context.tr(key));
    });
    _readyDoneSub = context.read<WatchCubit>().readyDone.listen((started) {
      if (!mounted) return;
      context.showSnack(
        context.tr(
          started
              ? TranslationKeys.roomReadyStarted
              : TranslationKeys.roomReadyEnded,
        ),
      );
    });
    // Second chance for the reaction catalogue: if the launch fetch failed (no
    // connectivity then, server down), retry now. A room is where reactions are
    // actually used, so this is where a stale palette matters. A no-op once the
    // server has confirmed the catalogue — and it never blocks the room.
    sl<EmojiCatalogCubit>().ensureFresh();
    // Same for the soundboard, and it matters more here: someone else can press
    // a clip this device has never seen, so the list wants to be current before
    // that happens rather than after.
    sl<MemeLibraryCubit>().ensureFresh();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _enableAutoPip();
      await _ensureName();
      await _askBatteryOnce();
    });
  }

  /// On entering a room, require a display name if none is set yet. The name is
  /// saved once (changeable later from Settings); backing out leaves the room.
  Future<void> _ensureName() async {
    if (!mounted || context.read<IdentityCubit>().hasName) return;
    final named = await NameDialog.show(context);
    if (!named && mounted && context.canPop()) context.pop();
  }

  /// PiP is Android-only (and not on web).
  bool get _pipSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Enable Android 12+ auto-enter PiP while in this room, so leaving the app
  /// floats the video. Disabled again when the room is left.
  Future<void> _enableAutoPip() async {
    if (!_pipSupported) return;
    try {
      if (await SimplePip.isAutoPipAvailable) {
        await SimplePip().setAutoPipMode();
      }
    } catch (_) {
      /* unsupported on this device */
    }
  }

  void _disableAutoPip() {
    if (!_pipSupported) return;
    try {
      SimplePip().setAutoPipMode(autoEnter: false);
    } catch (_) {}
  }

  /// Maps the PiP window's system buttons to room playback (which syncs all).
  void _onPipAction(PipAction action) {
    final cubit = context.read<WatchCubit>();
    switch (action) {
      case PipAction.play:
        if (!cubit.state.isPlaying) cubit.togglePlay();
      case PipAction.pause:
        if (cubit.state.isPlaying) cubit.togglePlay();
      case PipAction.rewind:
        cubit.seekBy(const Duration(seconds: -10));
      case PipAction.forward:
        cubit.seekBy(const Duration(seconds: 10));
      default:
        break;
    }
  }

  @override
  void dispose() {
    _throttleSub?.cancel();
    _deniedSub?.cancel();
    _readyDoneSub?.cancel();
    _noticeSub?.cancel();
    _roomNameSub?.cancel();
    sl<MobyScreen>().hide(RoutesNames.room, _mobyInfo);
    sl<ForegroundServiceController>().report(ForegroundServiceController.roomSource, ForegroundJobs.none);
    _disableAutoPip();
    super.dispose();
  }

  void _reportRoom(String? name) {
    sl<ForegroundServiceController>().report(
      ForegroundServiceController.roomSource,
      ForegroundJobs(
        count: 1,
        label: name ?? '',
        types: const [ForegroundServiceTypes.mediaPlayback, ForegroundServiceTypes.microphone],
      ),
    );
  }

  static const _batteryAskedKey = 'room_battery_asked';

  /// Once per install (Android): some phones (Xiaomi, Huawei, Oppo, Samsung)
  /// stop apps with the screen locked even with the service running. Explain,
  /// then open the system's "no battery limits" request.
  Future<void> _askBatteryOnce() async {
    if (!_pipSupported || !mounted) return;
    final storage = sl<KeyValueStorage>();
    if (storage.getBool(_batteryAskedKey) == true) return;
    try {
      if (await FlutterForegroundTask.isIgnoringBatteryOptimizations) return;
    } catch (_) {
      return;
    }
    await storage.setBool(_batteryAskedKey, true);
    if (!mounted) return;
    final allow = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr(TranslationKeys.roomBatteryTitle)),
        content: Text(ctx.tr(TranslationKeys.roomBatteryBody)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.tr(TranslationKeys.cancel)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.tr(TranslationKeys.roomBatteryAllow)),
          ),
        ],
      ),
    );
    if (allow == true) {
      try {
        await FlutterForegroundTask.requestIgnoreBatteryOptimization();
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = BlocListener<WatchCubit, WatchState>(
      listenWhen: (a, b) =>
          a.phase != b.phase ||
          a.videoReady != b.videoReady ||
          a.videoReplaced != b.videoReplaced ||
          a.transferTo != b.transferTo,
      listener: (context, state) {
        final target = state.transferTo;
        if (target != null) {
          // Everyone is taken to another room: close whatever is open over
          // this room (fullscreen video, a sheet), then open that room here.
          Navigator.of(context).popUntil((route) => route.settings is Page);
          context.showSnack(
            context.tr(TranslationKeys.roomTransferred).replaceAll('{room}', target.name),
          );
          context.pushReplacementNamed(RoutesNames.room, pathParameters: {'slug': target.slug});
          return;
        }
        if (state.videoReplaced) {
          // New video in this room: open it again so everything reloads.
          context.pushReplacementNamed(RoutesNames.room, pathParameters: {'slug': state.room?.slug ?? ''});
          return;
        }
        if (state.phase == WatchPhase.deleted) {
          context.showSnack(context.tr(TranslationKeys.roomDeleted));
          if (context.canPop()) context.pop();
        } else if (state.phase == WatchPhase.ready || state.videoReady) {
          // Re-arm auto-PiP once the room is ready AND again once the video
          // surface actually exists — the initState post-frame call (and even the
          // `ready` phase) can run before the surface is up, which on some devices
          // is too early for the system to honor auto-enter.
          _enableAutoPip();
        }
      },
      child: BlocBuilder<WatchCubit, WatchState>(
        buildWhen: (a, b) => a.phase != b.phase || a.room != b.room,
        builder: (context, state) {
          return switch (state.phase) {
            WatchPhase.initializing => const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            ),
            WatchPhase.error => Scaffold(
              appBar: AppBar(),
              body: StatusView(
                icon: Icons.error_outline_rounded,
                title: context.tr(
                  state.errorKey ?? TranslationKeys.errorUnknown,
                ),
                actionLabel: context.tr(TranslationKeys.close),
                onAction: () => context.pop(),
              ),
            ),
            WatchPhase.locked => Scaffold(
              appBar: AppBar(title: Text(state.room?.name ?? '')),
              body: const UnlockOverlay(),
            ),
            WatchPhase.noAccess => const _NoAccessView(),
            // Cameras taken out of the group float over the whole room.
            WatchPhase.deleted || WatchPhase.ready => const CameraNotices(
              child: Stack(children: [_RoomScaffold(), Positioned.fill(child: FloatingCameras())]),
            ),
          };
        },
      ),
    );

    if (!_pipSupported) return content;
    // Android Picture-in-Picture: floats the video over other apps. The PiP
    // window shows just the video (pipChild); system buttons drive playback,
    // and setIsPlaying keeps the play/pause icon in sync.
    return BlocListener<WatchCubit, WatchState>(
      listenWhen: (a, b) => a.isPlaying != b.isPlaying,
      listener: (_, state) => SimplePip().setIsPlaying(state.isPlaying),
      child: PipWidget(
        pipLayout: PipActionsLayout.mediaWithSeek10,
        onPipAction: _onPipAction,
        onPipEntered: () {
          SimplePip().setIsPlaying(context.read<WatchCubit>().state.isPlaying);
          // The small window shows only the movie: my camera turns off.
          context.read<CameraCubit>().stopMine();
        },
        // The event theme's effects stay off the small picture-in-picture video.
          pipChild: const NoEffectsZone(child: _PipVideoView()),
        child: content,
      ),
    );
  }
}

/// Shown when the room doesn't exist for this user, or they aren't (or are no
/// longer) a member of its private group: a lock, an explanation, and a way back.
class _NoAccessView extends StatelessWidget {
  const _NoAccessView();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 56,
                color: context.colors.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(
                context.tr(TranslationKeys.noAccessTitle),
                textAlign: TextAlign.center,
                style: context.text.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                context.tr(TranslationKeys.noAccessMessage),
                textAlign: TextAlign.center,
                style: context.text.bodyMedium?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.goNamed(RoutesNames.groups);
                  }
                },
                icon: const Icon(Icons.arrow_back_rounded),
                label: Text(context.tr(TranslationKeys.goBack)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The video view shown inside the Android PiP window. Reactions, chat and
/// join/leave notices float over it too, so backgrounding the app from portrait
/// keeps them visible — matching the fullscreen surface (which Android captures
/// whole, overlays and all).
class _PipVideoView extends StatelessWidget {
  const _PipVideoView();

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<WatchCubit>();
    final controller = cubit.videoController;
    // The PiP window is rendered outside the Scaffold/Material of the room, so
    // its text (chat + join/leave) and emoji would otherwise paint with Flutter's
    // "no Material" debug style — the yellow underline. A transparent Material
    // (with an explicit Directionality) supplies a real default text style and
    // kills the underline, without adding any background of its own.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        type: MaterialType.transparency,
        child: ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (controller == null)
                const SizedBox.expand()
              else
                Video(
                  controller: controller,
                  controls: NoVideoControls,
                  fit: BoxFit.contain,
                  // Keep playing with the screen locked or the app in the background
                  // (the room's foreground service keeps the app alive).
                  pauseUponEnteringBackgroundMode: false,
                ),
              FloatingReactions(stream: cubit.reactions),
              FloatingChatOverlay(stream: cubit.incomingChat),
              PresenceNotices(stream: cubit.presenceNotices),
              HandAlerts(stream: cubit.handAlerts),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoomScaffold extends StatelessWidget {
  const _RoomScaffold();

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      // Keyboard: 1..9 send reactions, Enter jumps to the Chat tab's input.
      child: RoomKeyShortcuts(
        onEnter: (ctx) {
          final cubit = ctx.read<WatchCubit>();
          final tabs = DefaultTabController.of(ctx);
          if (tabs.index == 0) {
            cubit.requestChatFocus(fullscreen: false);
          } else {
            tabs.animateTo(0);
            Future.delayed(kTabScrollDuration, () {
              if (!cubit.isClosed) cubit.requestChatFocus(fullscreen: false);
            });
          }
        },
        child: Scaffold(
          resizeToAvoidBottomInset: true,
          appBar: AppBar(
            titleSpacing: 0,
            // Only the title and menu read state — and only room/viewerCount, not
            // the video position which ticks several times a second. Scoping these
            // keeps a position tick from rebuilding the whole screen (which would
            // make incoming reactions/chat feel laggy).
            title: BlocBuilder<WatchCubit, WatchState>(
              buildWhen: (a, b) =>
                  a.room != b.room ||
                  a.viewerCount != b.viewerCount ||
                  a.videoNameLabel != b.videoNameLabel,
              builder: (context, state) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Tapping the (possibly truncated) name surfaces it in full as
                  // a snack — handy when the room title is ellipsized.
                  Row(
                    children: [
                      Flexible(
                        child: GestureDetector(
                          onTap: () {
                            final name = state.room?.name ?? '';
                            if (name.isNotEmpty) context.showSnack(name);
                          },
                          child: Text(
                            state.room?.name ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      // The video playing, beside the room name. In a series
                      // room tapping it opens the list to jump to another;
                      // otherwise it shows the full name.
                      if (state.videoNameLabel != null)
                        Flexible(
                          child: _VideoNameChip(
                            label: state.videoNameLabel!,
                            showArrow: state.room?.isSeries ?? false,
                            onTap: () {
                              if (state.room?.isSeries ?? false) {
                                showEpisodesSheet(context, context.read<WatchCubit>());
                              } else {
                                context.showSnack(state.videoNameLabel!);
                              }
                            },
                          ),
                        ),
                    ],
                  ),
                  Row(
                    children: [
                      Text(
                        '${state.viewerCount} ${context.tr(TranslationKeys.watching)}',
                        style: context.text.bodySmall,
                      ),
                      const SizedBox(width: 6),
                      // "Starts 21:00" / "In 25 min" while the schedule is ahead.
                      const Flexible(child: StartsAtChip()),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Center(child: SocketStatusIndicator()),
              ),
              BlocBuilder<WatchCubit, WatchState>(
                // Rebuild on subtitle changes too, so the "Subtitle settings"
                // entry appears the moment a subtitle is added (its visibility
                // depends on `subtitleUrl`, not just `room`).
                buildWhen: (a, b) =>
                    a.room != b.room ||
                    a.subtitleUrl != b.subtitleUrl ||
                    a.hostUserIds != b.hostUserIds ||
                    a.permissions != b.permissions ||
                    a.personalSubtitle != b.personalSubtitle ||
                    a.myUserId != b.myUserId ||
                    a.replayOn != b.replayOn ||
                    a.episodes.isEmpty != b.episodes.isEmpty,
                builder: (context, state) => _RoomMenu(state: state),
              ),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final totalHeight = constraints.maxHeight;
              const handleHeight = 20.0;
              // Guard against degenerate/transient constraints (e.g. a mid-
              // keyboard-animation frame giving maxHeight <= handleHeight): a
              // non-positive availableHeight would make the fraction math produce
              // negative SizedBox heights and throw.
              final availableHeight = (totalHeight - handleHeight).clamp(
                0.0,
                double.infinity,
              );

              return BlocBuilder<ChatDividerCubit, ChatDividerState>(
                builder: (context, divider) {
                  // Full call: the cameras fill the room and the movie stays
                  // small at the top (same place, so playback never restarts).
                  final camerasOn = context.select<CameraCubit, bool>((c) => c.state.anyOn);
                  final fullCall = divider.fullCall && camerasOn;
                  // Chat hidden or full call: the cameras take the chat's space.
                  final camerasFill = fullCall || divider.chatHidden;
                  final minHeight = context
                      .read<ChatDividerCubit>()
                      .minHeightFor(camerasFill: camerasFill && camerasOn);
                  final minFraction =
                      (minHeight / availableHeight)
                          .clamp(0.0, ChatDividerCubit.maxFraction);
                  final clampedFraction = divider.fraction.clamp(
                    minFraction,
                    ChatDividerCubit.maxFraction,
                  );
                  final bottomHeight = availableHeight * (fullCall ? 0.72 : clampedFraction);
                  // Chat closed and no cameras: nothing to show below, so the
                  // bottom section is only its buttons and the movie gets the rest.
                  final collapsed = divider.chatHidden && !camerasOn && !fullCall;

                  return Column(
                    children: [
                      // Top section: just the video player — fills all available
                      // space; the Video widget letterboxes to the real aspect ratio.
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // The event theme's effects stay off the video.
                            const NoEffectsZone(child: PlayerStage()),
                            FloatingReactions(
                              stream: context.read<WatchCubit>().reactions,
                            ),
                            PresenceNotices(
                              stream: context
                                  .read<WatchCubit>()
                                  .presenceNotices,
                            ),
                            DrawingOverlay(
                              stream: context.read<WatchCubit>().drawings,
                              userLookup: context
                                  .read<WatchCubit>()
                                  .presenceById,
                            ),
                            const DrawingCanvas(),
                            // Raised hands: a chip top-start while any are up,
                            // and a banner when someone raises one.
                            const PositionedDirectional(
                              top: 8,
                              start: 8,
                              child: HandsChip(),
                            ),
                            HandAlerts(
                              stream: context.read<WatchCubit>().handAlerts,
                            ),
                            // Replayed chat (recorded earlier), and live chat
                            // while the panel below doesn't show it: dragged
                            // down, covered by the keyboard, or on "Viewers".
                            FloatingChatOverlay(
                              stream: context.read<WatchCubit>().incomingChat,
                              shouldShow: (m) =>
                                  m.replay ||
                                  DefaultTabController.of(context).index != 0 ||
                                  context.read<ChatDividerCubit>().chatCollapsed,
                              maxVisible: 3,
                              bottomPadding: 56,
                            ),
                            const ResumePrompt(),
                            const ReadyCheckPanel(),
                            // Who is talking: a dot above the seek bar (tap
                            // shows or hides the names).
                            const Positioned(
                              left: 0,
                              right: 0,
                              bottom: 40,
                              child: Center(child: SpeakingDot()),
                            ),
                          ],
                        ),
                      ),
                      // Drag handle
                      if (collapsed) const SizedBox.shrink() else if (!fullCall) GestureDetector(
                        onVerticalDragUpdate: (details) {
                          context.read<ChatDividerCubit>().setFraction(
                            ((bottomHeight - details.delta.dy) /
                                availableHeight),
                            availableHeight: availableHeight,
                            minHeight: minHeight,
                          );
                        },
                        child: Container(
                          height: handleHeight,
                          color: Colors.transparent,
                          child: Center(
                            child: Container(
                              width: 40,
                              height: 4,
                              decoration: BoxDecoration(
                                color: Colors.grey.shade400,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Bottom section: buttons + reaction bar + chat
                      SizedBox(
                        height: collapsed ? null : bottomHeight,
                        child: Column(
                          mainAxisSize: collapsed ? MainAxisSize.min : MainAxisSize.max,
                          children: [
                            const WaitBanner(),
                            // Answers to an invite, or to the scheduled time.
                            const RsvpBar(),
                            // Cameras: a row while the chat is open; the whole
                            // space when the chat is hidden or in a full call.
                            if (!camerasFill)
                              const CameraStrip()
                            else if (camerasOn)
                              const Expanded(child: CameraGrid()),
                            // Action buttons row — emojis moved to their own row
                            // below it. Scrolls sideways on narrow screens rather
                            // than overflowing.
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const CameraButton(),
                                      // The mic sits beside the camera.
                                      const VoiceButton(),
                                      const FullCallButton(),
                                      const ChatToggleButton(),
                                      const HandRaiseButton(),
                                      const ReadyCheckButton(),
                                      const MemeBoardButton(),
                                      const SizedBox(width: 4),
                                      const BookmarkButton(),
                                      const SizedBox(width: 4),
                                      const DownloadButton(),
                                      const DrawToggleButton(),
                                      const ControlsLockButton(),
                                      const SizedBox(width: 8),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            // Emoji reaction strip, on its own row under the buttons.
                            Padding(
                              // With the chat hidden nothing sits under the
                              // emojis, so keep them off the phone's bottom edge.
                              padding: EdgeInsets.only(
                                top: 2,
                                bottom: 6 + (camerasFill ? MediaQuery.paddingOf(context).bottom : 0),
                              ),
                              child: const ReactionBar(),
                            ),
                            if (!camerasFill) TabBar(
                              tabs: [
                                Tab(text: context.tr(TranslationKeys.chatTab)),
                                Tab(
                                  text: context.tr(TranslationKeys.viewersTab),
                                ),
                              ],
                            ),
                            if (!camerasFill) Expanded(
                              child: LayoutBuilder(
                                builder: (context, panel) {
                                  context.read<ChatDividerCubit>().panelHeight =
                                      panel.maxHeight;
                                  return const TabBarView(
                                    children: [ChatPanel(), ViewersPanel()],
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Per-room actions: resync / change source / subtitle (embed rooms) and
/// delete (user-created rooms).
/// The room's ⋮ menu in the fullscreen control stack, as a dark round button.
class FullscreenRoomMenu extends StatelessWidget {
  const FullscreenRoomMenu({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WatchCubit, WatchState>(
      buildWhen: (a, b) =>
          a.room != b.room ||
          a.subtitleUrl != b.subtitleUrl ||
          a.hostUserIds != b.hostUserIds ||
          a.permissions != b.permissions ||
          a.personalSubtitle != b.personalSubtitle ||
          a.myUserId != b.myUserId ||
          a.replayOn != b.replayOn ||
          a.subtitleLook != b.subtitleLook ||
          a.episodes.isEmpty != b.episodes.isEmpty,
      builder: (context, state) => _RoomMenu(state: state, fullscreen: true),
    );
  }
}

class _RoomMenu extends StatelessWidget {
  const _RoomMenu({required this.state, this.fullscreen = false});
  final WatchState state;

  /// Opened from fullscreen: a dark round button, and leaving closes the
  /// fullscreen view and the room together.
  final bool fullscreen;

  /// Leaves the room page (and the fullscreen view on top of it, if open).
  void _leave(BuildContext context) {
    if (!fullscreen) {
      if (context.canPop()) context.pop();
      return;
    }
    final nav = Navigator.of(context);
    nav.pop();
    if (nav.canPop()) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<WatchCubit>();
    final room = state.room;
    final canMove = _moveTargets(room).isNotEmpty;
    final manager = _isManager(room);
    return PopupMenuButton<String>(
      tooltip: fullscreen ? context.tr(TranslationKeys.roomOptions) : null,
      onSelected: (value) => _handle(context, cubit, value),
      child: fullscreen
          ? Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.45),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.more_vert_rounded, size: 20, color: Colors.white),
            )
          : null,
      itemBuilder: (context) => [
        if (state.isExternal) ...[
          PopupMenuItem(
            value: 'resync',
            child: _item(
              Icons.sync_rounded,
              context.tr(TranslationKeys.resync),
            ),
          ),
          PopupMenuItem(
            value: 'source',
            child: _item(
              Icons.swap_horiz_rounded,
              context.tr(TranslationKeys.changeSource),
            ),
          ),
        ],
        // Subtitles work for every room type (file rooms load it as a track,
        // external rooms as an overlay).
        PopupMenuItem(
          value: 'subtitle',
          child: _item(
            Icons.subtitles_outlined,
            context.tr(TranslationKeys.addSubtitle),
          ),
        ),
        // Find a subtitle online (OpenSubtitles) instead of uploading a file.
        PopupMenuItem(
          value: 'online_subtitle',
          child: _item(
            Icons.translate_rounded,
            context.tr(TranslationKeys.downloadSubtitle),
          ),
        ),
        // Back from this viewer's own subtitle to the room's general one.
        if (state.personalSubtitle)
          PopupMenuItem(
            value: 'general_subtitle',
            child: _item(
              Icons.groups_outlined,
              context.tr(TranslationKeys.subtitleUseGeneral),
            ),
          ),
        // Hide / show the subtitles on this device.
        if (state.subtitleUrl != null)
          PopupMenuItem(
            value: 'toggle_subtitles',
            child: _item(
              state.subtitleLook.hidden ? Icons.subtitles_outlined : Icons.subtitles_off_outlined,
              context.tr(
                state.subtitleLook.hidden ? TranslationKeys.subtitleShow : TranslationKeys.subtitleHide,
              ),
            ),
          ),
        // Tune the loaded subtitle (timing/thickness/size), shared with the room.
        if (state.subtitleUrl != null)
          PopupMenuItem(
            value: 'subtitle_settings',
            child: _item(
              Icons.tune_rounded,
              context.tr(TranslationKeys.subtitleSettings),
            ),
          ),
        // Keep a copy of the subtitle now on screen on this device.
        if (state.subtitleUrl != null)
          PopupMenuItem(
            value: 'save_subtitle',
            child: _item(
              Icons.file_download_outlined,
              context.tr(TranslationKeys.subtitleSaveFile),
            ),
          ),
        // Series rooms: the episode list (switch / add / rename / delete).
        // Whoever may add videos can also start a series from a plain
        // upload/download/local room.
        if ((room?.isSeries ?? false) ||
            (state.can(RoomAction.add) && _supportsEpisodes(room)))
          PopupMenuItem(
            value: 'episodes',
            child: _item(
              Icons.video_library_outlined,
              context.tr(TranslationKeys.roomEpisodes),
            ),
          ),
        // Recorded chat + reactions fly over the video at their moment.
        if (!(room?.isTv ?? false))
          PopupMenuItem(
            value: 'replay',
            child: Row(
              children: [
                const Icon(Icons.replay_circle_filled_outlined, size: 18),
                const SizedBox(width: 10),
                Flexible(child: Text(context.tr(TranslationKeys.roomReplayReactions))),
                const SizedBox(width: 8),
                Icon(
                  state.replayOn
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  size: 20,
                  color: state.replayOn ? context.colors.primary : null,
                ),
              ],
            ),
          ),
        // Local rooms: swap the on-device copy (recovers from a wrong pick).
        if (room?.roomType.isLocal ?? false)
          PopupMenuItem(
            value: 'replace_local',
            child: _item(
              Icons.file_upload_outlined,
              context.tr(TranslationKeys.replaceLocalFile),
            ),
          ),
        // The creator, or a member with the privilege: take everyone here to
        // another room of the group.
        if ((room?.slug ?? '').isNotEmpty && room?.groupId != null && state.can(RoomAction.transfer))
          PopupMenuItem(
            value: 'transfer',
            child: _item(Icons.move_up_rounded, context.tr(TranslationKeys.roomTransfer)),
          ),
        // Room creator or the group's owner: move the room to another group.
        if (canMove)
          PopupMenuItem(
            value: 'move',
            child: _item(
              Icons.drive_file_move_outline,
              context.tr(TranslationKeys.moveToGroup),
            ),
          ),
        // The room's creator (its host): schedule a watch time and choose
        // what the other members may do.
        if (manager) ...[
          PopupMenuItem(
            value: 'schedule',
            child: _item(
              Icons.event_rounded,
              context.tr(TranslationKeys.roomSchedule),
            ),
          ),
          PopupMenuItem(
            value: 'privileges',
            child: _item(
              Icons.admin_panel_settings_outlined,
              context.tr(TranslationKeys.roomPrivileges),
            ),
          ),
        ],
        if ((room?.slug ?? '').isNotEmpty && room?.groupId != null)
          PopupMenuItem(
            value: 'invite',
            child: _item(
              Icons.notifications_active_outlined,
              context.tr(TranslationKeys.inviteToWatch),
            ),
          ),
        if ((room?.slug ?? '').isNotEmpty)
          PopupMenuItem(
            value: 'share',
            child: _item(
              Icons.share_rounded,
              context.tr(TranslationKeys.share),
            ),
          ),
        // Creator, or a member allowed to edit: delete the video, keep the
        // room (a series room picks the episode).
        if ((room?.slug ?? '').isNotEmpty &&
            state.can(RoomAction.edit) &&
            room?.roomType != RoomType.empty &&
            room?.roomType != RoomType.tv)
          PopupMenuItem(
            value: 'delete_video',
            child: _item(
              Icons.videocam_off_outlined,
              context.tr(TranslationKeys.deleteVideo),
            ),
          ),
        // Creator, group owner, or a member allowed to delete the room.
        if ((room?.isUserCreated ?? false) &&
            (_ownsRoom(room) || state.can(RoomAction.delete)))
          PopupMenuItem(
            value: 'delete',
            child: _item(
              Icons.delete_outline_rounded,
              context.tr(TranslationKeys.deleteRoom),
            ),
          ),
        // Everyone: the helper, which knows this room and what you may do in it.
        if (cubit.mobyOn)
          PopupMenuItem(
            value: 'moby',
            child: _item(Icons.smart_toy_outlined, context.tr(TranslationKeys.mobyHelper)),
          ),
        // Everyone: video and voice-call volume on this device.
        PopupMenuItem(
          value: 'volume',
          child: _item(
            Icons.tune_rounded,
            context.tr(TranslationKeys.volume),
          ),
        ),
        PopupMenuItem(
          value: 'leave',
          child: _item(
            Icons.logout_rounded,
            context.tr(TranslationKeys.leaveRoom),
          ),
        ),
      ],
    );
  }

  Widget _item(IconData icon, String label) => Row(
    children: [Icon(icon, size: 18), const SizedBox(width: 10), Text(label)],
  );

  Future<void> _handle(
    BuildContext context,
    WatchCubit cubit,
    String value,
  ) async {
    switch (value) {
      case 'resync':
        cubit.requestResync();
      case 'volume':
        await _volumeSheet(context, cubit);
      case 'leave':
        _leave(context);
      case 'source':
        await _changeSource(context, cubit);
      case 'subtitle':
        await _pickSubtitle(context, cubit);
      case 'online_subtitle':
        await _openOnlineSubtitles(context, cubit);
      case 'general_subtitle':
        cubit.useRoomSubtitle();
        context.showSnack(context.tr(TranslationKeys.subtitleGeneralOn));
      case 'toggle_subtitles':
        cubit.setSubtitlesHidden(!state.subtitleLook.hidden);
      case 'subtitle_settings':
        await showSubtitleSettingsSheet(context, cubit);
      case 'save_subtitle':
        await _saveSubtitle(context, cubit);
      case 'invite':
        final room = state.room;
        if (room?.groupId != null) {
          await showInviteSheet(
            context,
            slug: room!.slug,
            groupId: room.groupId!,
            myUserId: sl<AuthCubit>().state.user?.id,
          );
        }
      case 'share':
        await _share(context, state.room);
      case 'replace_local':
        await cubit.replaceLocalFile();
      case 'move':
        await _move(context, cubit);
      case 'transfer':
        await transferEveryone(context, cubit);
      case 'moby':
        await askMoby(context, route: RoutesNames.room);
      case 'episodes':
        await showEpisodesSheet(context, cubit);
      case 'replay':
        cubit.toggleReplay();
        context.showSnack(
          context.tr(
            cubit.state.replayOn
                ? TranslationKeys.roomReplayOn
                : TranslationKeys.roomReplayOff,
          ),
        );
      case 'schedule':
        await showScheduleSheet(context, cubit);
      case 'privileges':
        await showPermissionsSheet(context, cubit);
      case 'delete':
        await _delete(context, cubit);
      case 'delete_video':
        await _deleteVideo(context, cubit);
    }
  }

  /// Video and voice-call volume, kept on this device.
  Future<void> _volumeSheet(BuildContext context, WatchCubit cubit) async {
    final voice = context.read<VoiceCubit>();
    var video = cubit.videoVolume;
    var call = voice.voiceVolume;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ctx.tr(TranslationKeys.volume), style: ctx.text.titleMedium),
                const SizedBox(height: 12),
                _volumeRow(ctx, Icons.movie_outlined, TranslationKeys.videoVolume, video, 1, (v) {
                  setLocal(() => video = v);
                  cubit.setVideoVolume(v);
                }),
                _volumeRow(ctx, Icons.mic_none_rounded, TranslationKeys.voiceVolume, call, 2, (v) {
                  setLocal(() => call = v);
                  voice.setVoiceVolume(v);
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _volumeRow(BuildContext context, IconData icon, String label, double value, double max, ValueChanged<double> onChanged) {
    return Row(
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 8),
        SizedBox(width: 96, child: Text(context.tr(label))),
        Expanded(child: Slider(value: value, max: max, divisions: (max * 20).round(), onChanged: onChanged)),
        SizedBox(
          width: 44,
          child: Text('${(value * 100).round()}%', textDirection: TextDirection.ltr, textAlign: TextAlign.end),
        ),
      ],
    );
  }

  /// Host: confirm and delete the room's video. With several episodes, the
  /// host chooses which one.
  Future<void> _deleteVideo(BuildContext context, WatchCubit cubit) async {
    await cubit.loadEpisodes();
    if (!context.mounted) return;
    final episodes = cubit.state.episodes;
    final choose = episodes.length > 1;
    int? chosen;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(ctx.tr(TranslationKeys.deleteVideo)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ctx.tr(choose
                    ? TranslationKeys.deleteVideoChoose
                    : TranslationKeys.deleteVideoHint)),
                if (choose) ...[
                  const SizedBox(height: 8),
                  RadioGroup<int>(
                    groupValue: chosen,
                    onChanged: (v) => setLocal(() => chosen = v),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final ep in episodes)
                          RadioListTile<int>(
                            value: ep.id,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${ep.position}. ${ep.title}'),
                            subtitle: ep.isCurrent
                                ? Text(ctx.tr(TranslationKeys.deleteVideoCurrent))
                                : null,
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => ctx.pop(false),
              child: Text(ctx.tr(TranslationKeys.cancel)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: ctx.colors.error),
              onPressed: choose && chosen == null ? null : () => ctx.pop(true),
              child: Text(ctx.tr(TranslationKeys.delete)),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    final error = await cubit.deleteVideo(episodeId: choose ? chosen : null);
    if (!context.mounted) return;
    context.showSnack(context.tr(error ?? TranslationKeys.videoDeleted));
  }

  /// Room types the server allows episodes for.
  bool _supportsEpisodes(Room? room) {
    final t = room?.roomType;
    return t == RoomType.upload || t == RoomType.download || t == RoomType.local;
  }

  /// The room's host — its creator (or, for a room with no recorded creator,
  /// whoever the server's `room_host` names). May schedule the room, toggle
  /// host-only playback and manage episodes.
  bool _isManager(Room? room) {
    if (room == null || room.slug.isEmpty) return false;
    return state.isHost;
  }

  /// The groups [room] can be moved to — the user's other groups — or empty
  /// when the user may not move it (only the room's creator or the owner of its
  /// current group can).
  List<Group> _moveTargets(Room? room) {
    if (room == null || room.slug.isEmpty || !_ownsRoom(room)) return const [];
    return sl<GroupsCubit>().state.groups.where((g) => g.id != room.groupId).toList();
  }

  /// True for the room's creator and the owner of its group.
  bool _ownsRoom(Room? room) {
    if (room == null) return false;
    final myId = sl<AuthCubit>().state.user?.id;
    if (myId != null && room.createdBy == myId) return true;
    return sl<GroupsCubit>().state.byId(room.groupId)?.isOwner ?? false;
  }

  /// Picks one of the user's other groups and moves the room there.
  Future<void> _move(BuildContext context, WatchCubit cubit) async {
    final targets = _moveTargets(state.room);
    if (targets.isEmpty) return;
    final groupId = await showGroupPickerSheet(
      context,
      title: context.tr(TranslationKeys.moveToGroup),
      groups: targets,
    );
    if (groupId == null) return;
    final error = await cubit.moveToGroup(groupId);
    if (!context.mounted) return;
    context.showSnack(context.tr(error ?? TranslationKeys.roomMoved));
  }

  /// Opens a share sheet for the room's deep link: a QR to scan, plus copy and
  /// system-share actions. The link points at `/room/:slug`, which the router
  /// deep-links straight into this page.
  Future<void> _share(BuildContext context, Room? room) async {
    final slug = room?.slug ?? '';
    if (slug.isEmpty) return;
    final url = AppConfig.roomUrl(slug);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      // Taller than the default 9/16 cap with the "Share a copy" row.
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                room?.name ?? ctx.tr(TranslationKeys.shareRoom),
                style: ctx.text.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: QrImageView(
                  data: url,
                  size: 200,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                ctx.tr(TranslationKeys.scanToJoin),
                style: ctx.text.bodySmall,
              ),
              const SizedBox(height: 4),
              SelectableText(
                url,
                textAlign: TextAlign.center,
                style: ctx.text.bodySmall,
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: url));
                      if (!ctx.mounted) return;
                      Navigator.of(ctx).pop();
                      if (context.mounted) {
                        context.showSnack(
                          context.tr(TranslationKeys.linkCopied),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_rounded),
                    label: Text(ctx.tr(TranslationKeys.copyLink)),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      Navigator.of(ctx).pop();
                      await SharePlus.instance.share(
                        ShareParams(text: url, subject: room?.name),
                      );
                    },
                    icon: const Icon(Icons.ios_share_rounded),
                    label: Text(ctx.tr(TranslationKeys.share)),
                  ),
                ],
              ),
              const Divider(height: 20),
              // A link that lets someone copy this room into their own group.
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.copy_all_rounded),
                title: Text(ctx.tr(TranslationKeys.shareCopy)),
                subtitle: Text(ctx.tr(TranslationKeys.shareCopyHint)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  if (context.mounted) {
                    ShareCopySheet.show(
                      context,
                      slug: slug,
                      roomName: room?.name,
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _changeSource(BuildContext context, WatchCubit cubit) async {
    final controller = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr(TranslationKeys.changeSource)),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            hintText: ctx.tr(TranslationKeys.changeSourceUrlHint),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => ctx.pop(),
            child: Text(ctx.tr(TranslationKeys.cancel)),
          ),
          FilledButton(
            onPressed: () => ctx.pop(controller.text.trim()),
            child: Text(ctx.tr(TranslationKeys.save)),
          ),
        ],
      ),
    );
    if (url != null && url.isNotEmpty) cubit.changeSource(url);
  }

  /// Opens the OpenSubtitles search page for this room. A "For everyone" pick
  /// is uploaded there and arrives back through the room's `subtitle_changed`
  /// listener; a "For me only" pick comes back as a file shown on this device.
  Future<void> _openOnlineSubtitles(BuildContext context, WatchCubit cubit) async {
    final room = state.room;
    if (room == null || room.slug.isEmpty) return;
    final result = await context.pushNamed<Map<String, String>>(
      RoutesNames.subtitles,
      pathParameters: {'slug': room.slug},
      // `videoFilename` is the torrent/file release name (carries the `SxxExx`
      // the subtitle search needs); `magnet` is the fallback name source when no
      // file has been resolved yet.
      extra: {
        'imdbId': room.imdbId,
        'title': room.name,
        'release': room.videoFilename,
        'magnet': room.magnet,
        'canShare': cubit.state.can(RoomAction.subtitles),
      },
    );
    if (result == null || cubit.isClosed) return;
    final personal = result['personal'];
    if (personal != null) {
      final error = await cubit.applyPersonalSubtitle(personal);
      if (context.mounted) context.showSnack(context.tr(error ?? TranslationKeys.subtitlePersonalOn));
    } else if (result['shared'] != null) {
      // The room's new subtitle replaces a personal one here too.
      cubit.useRoomSubtitle();
    }
  }

  Future<void> _pickSubtitle(BuildContext context, WatchCubit cubit) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['srt', 'vtt'],
    );
    final path = file?.path;
    if (path == null || !context.mounted) return;
    // With the `subtitles` privilege: for this viewer or the whole room.
    // Without it the subtitle is for this viewer only.
    var forEveryone = false;
    if (cubit.state.can(RoomAction.subtitles)) {
      final choice = await _askSubtitleTarget(context);
      if (choice == null || !context.mounted) return;
      forEveryone = choice;
    }
    if (!forEveryone) {
      final error = await cubit.applyPersonalSubtitle(path);
      if (context.mounted) context.showSnack(context.tr(error ?? TranslationKeys.subtitlePersonalOn));
      return;
    }
    final error = await cubit.uploadSubtitle(path);
    if (!context.mounted) return;
    context.showSnack(
      error == null
          ? context.tr(TranslationKeys.subtitleAdded)
          : context.tr(error),
    );
  }

  /// "For me only" (false) or "For everyone" (true); null when dismissed.
  Future<bool?> _askSubtitleTarget(BuildContext context) {
    return showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                ctx.tr(TranslationKeys.subtitleChooseTarget),
                style: ctx.text.titleMedium,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.person_outline_rounded),
              title: Text(ctx.tr(TranslationKeys.subtitleForMe)),
              onTap: () => Navigator.of(ctx).pop(false),
            ),
            ListTile(
              leading: const Icon(Icons.groups_outlined),
              title: Text(ctx.tr(TranslationKeys.subtitleForEveryone)),
              onTap: () => Navigator.of(ctx).pop(true),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// Saves the subtitle now on screen (the room's or a personal one) to a
  /// place the viewer picks on this device.
  Future<void> _saveSubtitle(BuildContext context, WatchCubit cubit) async {
    final url = cubit.state.subtitleUrl;
    if (url == null || url.isEmpty) return;
    final dialogTitle = context.tr(TranslationKeys.subtitleSaveFile);
    try {
      final bytes = Uint8List.fromList(await cubit.currentSubtitleBytes());
      final ext = Uri.parse(url).path.toLowerCase().endsWith('.vtt') ? 'vtt' : 'srt';
      final base = WatchState.readableVideoName(cubit.state.room?.videoFilename, slug: cubit.state.room?.slug) ??
          cubit.state.room?.name ??
          'subtitle';
      final safe = base.replaceAll(RegExp(r'[\\/:*?"<>|]+'), ' ').trim();
      final saved = await FilePicker.saveFile(
        fileName: '${safe.isEmpty ? 'subtitle' : safe}.$ext',
        bytes: bytes,
        dialogTitle: dialogTitle,
        type: FileType.custom,
        allowedExtensions: [ext],
      );
      if (saved == null || !context.mounted) return;
      context.showSnack(context.tr(TranslationKeys.subtitleSaved));
    } catch (_) {
      if (context.mounted) context.showSnack(context.tr(TranslationKeys.subtitleSaveFailed));
    }
  }

  Future<void> _delete(BuildContext context, WatchCubit cubit) async {
    final needsPassword = state.room?.hasPassword ?? false;
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr(TranslationKeys.deleteRoom)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(ctx.tr(TranslationKeys.deleteRoomConfirm)),
            if (needsPassword) ...[
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: ctx.tr(TranslationKeys.password),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => ctx.pop(false),
            child: Text(ctx.tr(TranslationKeys.cancel)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ctx.colors.error),
            onPressed: () => ctx.pop(true),
            child: Text(ctx.tr(TranslationKeys.delete)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final error = await cubit.deleteRoom(
      password: needsPassword ? controller.text : null,
    );
    if (!context.mounted) return;
    if (error == null) {
      _leave(context);
    } else {
      context.showSnack(context.tr(error));
    }
  }
}

/// The playing video's name in the top bar: a small tappable chip that opens
/// the video list.
class _VideoNameChip extends StatelessWidget {
  const _VideoNameChip({required this.label, required this.onTap, this.showArrow = true});

  final String label;
  final VoidCallback onTap;

  /// The drop-down arrow, when tapping opens the video list.
  final bool showArrow;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.primary;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 8),
      child: Material(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(8, 3, 4, 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w700),
                  ),
                ),
                if (showArrow)
                  Icon(Icons.arrow_drop_down_rounded, size: 18, color: color)
                else
                  const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Take everyone to another room": pick a room of the same group, agree,
/// and everyone in this room (this phone too) is moved there. Also what Moby
/// opens when asked to move the room.
Future<void> transferEveryone(BuildContext context, WatchCubit cubit) async {
  final room = cubit.state.room;
  final groupId = room?.groupId;
  if (room == null || groupId == null) return;
  if (!cubit.state.can(RoomAction.transfer)) {
    context.showSnack(context.tr(TranslationKeys.roomNoPermission));
    return;
  }
  final res = await sl<GetRoomsUseCase>()(GetRoomsParams(groupId: groupId));
  if (!context.mounted) return;
  final rooms = res.fold((_) => null, (list) => list);
  if (rooms == null) {
    context.showSnack(context.tr(TranslationKeys.errorUnknown));
    return;
  }
  // A room with a password would stop the others at its door.
  final targets = rooms.where((r) => r.slug != room.slug && !r.hasPassword).toList();
  final target = await showModalBottomSheet<Room>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(ctx.tr(TranslationKeys.roomTransfer), style: ctx.text.titleMedium),
          ),
          if (targets.isEmpty)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(ctx.tr(TranslationKeys.roomTransferNone)),
            ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final r in targets)
                  ListTile(
                    leading: const Icon(Icons.meeting_room_outlined),
                    title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => Navigator.of(ctx).pop(r),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
  if (target == null || !context.mounted) return;
  final agreed = await confirmDialog(
    context,
    title: context.tr(TranslationKeys.roomTransfer),
    message: context.tr(TranslationKeys.roomTransferConfirm).replaceAll('{room}', target.name),
    confirmLabel: context.tr(TranslationKeys.ok),
  );
  if (!agreed || !context.mounted) return;
  final error = await cubit.transferEveryone(target.slug);
  if (error != null && context.mounted) context.showSnack(context.tr(error));
}
