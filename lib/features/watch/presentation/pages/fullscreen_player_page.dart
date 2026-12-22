import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../bloc/fullscreen_ui/fullscreen_ui_cubit.dart';
import '../bloc/fullscreen_ui/fullscreen_ui_state.dart';
import '../bloc/watch_cubit.dart';
import '../bloc/watch_state.dart';
import '../widgets/bookmark_button.dart';
import '../widgets/controls_lock_button.dart';
import '../widgets/draw_toggle_button.dart';
import '../widgets/drawing_canvas.dart';
import '../widgets/drawing_overlay.dart';
import '../widgets/floating_chat_overlay.dart';
import '../widgets/floating_reactions.dart';
import '/features/memes/presentation/widgets/fullscreen_meme_button.dart';
import '/features/memes/presentation/widgets/fullscreen_soundboard_panel.dart';
import '../widgets/fullscreen_bookmarks_panel.dart';
import '../widgets/fullscreen_controls.dart';
import '../widgets/fullscreen_messages.dart';
import '../widgets/fullscreen_reaction_bar.dart';
import '../widgets/hand_widgets.dart';
import '../widgets/presence_notices.dart';
import '../widgets/ready_check_widgets.dart';
import '../widgets/resume_prompt.dart';
import '../widgets/video_surface.dart';
import 'room_page.dart' show FullscreenRoomMenu;
import '/features/cache/data/cache_manager.dart';
import '/features/cache/presentation/widgets/download_button.dart';
import '/features/rooms/domain/entities/room.dart';
import '/injections/injection.dart' show sl;
import '/logic/storage/key_value_storage.dart';
import '../widgets/room_key_shortcuts.dart';
import '../widgets/camera_widgets.dart';

/// Full-screen, landscape view of the room's video. Reuses the room's
/// [WatchCubit] (provided by the parent) for playback, and a page-scoped
/// [FullscreenUiCubit] for the overlay's UI state + the landscape/immersive
/// lifecycle — so the page itself is a plain StatelessWidget ().
class FullscreenPlayerPage extends StatelessWidget {
  const FullscreenPlayerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      // Eager so creating the cubit forces landscape + immersive mode on entry,
      // and closing it (on pop) restores portrait + the system bars.
      lazy: false,
      create: (_) => FullscreenUiCubit(),
      child: const _FullscreenView(),
    );
  }
}

class _FullscreenView extends StatelessWidget {
  const _FullscreenView();

  @override
  Widget build(BuildContext context) {
    final watch = context.read<WatchCubit>();
    final ui = context.read<FullscreenUiCubit>();
    // Keyboard: 1..9 send reactions, Enter opens the messages panel + input,
    // Esc closes the panel again.
    return RoomKeyShortcuts(
      onEscape: (_) {
        if (!ui.state.messagesOpen) return false;
        FocusManager.instance.primaryFocus?.unfocus();
        ui.closeMessages();
        return true;
      },
      onEnter: (_) {
        if (!ui.state.messagesOpen) ui.toggleMessages();
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => watch.requestChatFocus(fullscreen: true),
        );
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        // The cameras sit beside the movie; everything below stays on the
        // movie's side.
        body: CameraNotices(
          child: CameraSplitView(
            movie: Stack(
          fit: StackFit.expand,
          children: [
            VideoSurface(
              fullscreen: true,
              controlsVisibility: ui.controlsVisible,
              onToggleFullscreen: () => Navigator.of(context).maybePop(),
            ),
            // Reactions + chat float over the video. Both ignore pointers so taps
            // reach the player.
            FloatingReactions(stream: watch.reactions),
            FloatingChatOverlay(stream: watch.incomingChat),
            PresenceNotices(stream: watch.presenceNotices),

            // "X is writing…" floats over the video while the messages panel is
            // closed (the open panel shows its own indicator).
            BlocBuilder<FullscreenUiCubit, FullscreenUiState>(
              buildWhen: (a, b) =>
                  a.messagesOpen != b.messagesOpen ||
                  a.bookmarksOpen != b.bookmarksOpen,
              builder: (context, state) =>
                  state.messagesOpen || state.bookmarksOpen
                  ? const SizedBox.shrink()
                  : const _FloatingTyping(),
            ),

            // Drawings render over the video (pointer-transparent); the canvas
            // above captures touches only while draw mode is on. Both sit *under*
            // the control stack below, so its buttons (incl. the draw toggle to
            // exit) stay tappable.
            DrawingOverlay(
              stream: watch.drawings,
              userLookup: watch.presenceById,
            ),
            const DrawingCanvas(),

            // "X raised a hand" banner, the "continue from" offer and a running
            // ready check — all inside the player, so they show in fullscreen.
            HandAlerts(stream: watch.handAlerts),
            const ResumePrompt(),
            const ReadyCheckPanel(),

            // The emoji button and the control-stack button float over the
            // video: drag either one anywhere. Each panel opens toward the side
            // of the screen with more room (see [_FloatingToggle]).
            SafeArea(
              child: BlocBuilder<FullscreenUiCubit, FullscreenUiState>(
                builder: (context, state) => LayoutBuilder(
                  builder: (context, area) => Stack(
                    children: [
                      _FloatingToggle(
                        storageKey: 'fs_emoji_button_pos',
                        area: area.biggest,
                        // In the top corner, at the edge: its column opens
                        // downward. The controls button sits beside it and its
                        // row opens sideways, so the two never meet.
                        startSlot: 0,
                        expanded: state.reactionsExpanded,
                        collapsedIcon: Icons.add_reaction_outlined,
                        onTap: ui.toggleReactions,
                        // One column above / below the button, never taller
                        // than the room left there (it scrolls).
                        below: true,
                        panelBuilder: (room) => ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: room.height),
                          child: const FullscreenReactionBar(axis: Axis.vertical),
                        ),
                      ),
                      _FloatingToggle(
                        storageKey: 'fs_controls_button_pos',
                        area: area.biggest,
                        startSlot: 1,
                        expanded: state.controlsExpanded,
                        collapsedIcon: Icons.tune_rounded,
                        onTap: ui.toggleControls,
                        // One row beside the button; scrolls sideways when
                        // wider than the room left there.
                        panelBuilder: (room) => ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: room.width),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                const FullscreenHandButton(),
                                const SizedBox(width: 10),
                                const FullscreenReadyButton(),
                                const SizedBox(width: 10),
                                FullscreenMessagesButton(
                                  open: state.messagesOpen,
                                  onTap: ui.toggleMessages,
                                ),
                                const SizedBox(width: 10),
                                const FullscreenVoiceButton(),
                                const SizedBox(width: 10),
                                // My camera, separate from the mic.
                                const CameraButton(fullscreen: true),
                                const SizedBox(width: 10),
                                FullscreenBookmarkButton(
                                  open: state.bookmarksOpen,
                                  onTap: ui.toggleBookmarks,
                                ),
                                const SizedBox(width: 10),
                                FullscreenMemeButton(
                                  open: state.soundboardOpen,
                                  onTap: ui.toggleSoundboard,
                                ),
                                const SizedBox(width: 10),
                                const FullscreenDrawButton(),
                                const SizedBox(width: 10),
                                const FullscreenLockButton(),
                                // Save offline, as in the vertical view.
                                const _FullscreenDownload(),
                                // The room's ⋮ menu from the vertical top bar.
                                const SizedBox(width: 10),
                                const FullscreenRoomMenu(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Top-center: viewer count (hides with the controls).
            SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FullscreenViewerCount(visibility: ui.controlsVisible),
                      const SizedBox(height: 6),
                      // Raised hands (the top-start corner holds the side
                      // toggles in fullscreen).
                      const HandsChip(),
                    ],
                  ),
                ),
              ),
            ),

            // Bottom-center: who is talking, as a dot (tap shows or hides the
            // names). Rises above the seek bar while the controls show.
            SafeArea(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ValueListenableBuilder<bool>(
                  valueListenable: ui.controlsVisible,
                  builder: (context, visible, child) => AnimatedPadding(
                    duration: const Duration(milliseconds: 200),
                    padding: EdgeInsets.only(bottom: visible ? 48 : 0),
                    child: child,
                  ),
                  child: const SpeakingDot(),
                ),
              ),
            ),

            // The messages side panel slides in from the right when open.
            BlocBuilder<FullscreenUiCubit, FullscreenUiState>(
              buildWhen: (a, b) => a.messagesOpen != b.messagesOpen,
              builder: (context, state) => FullscreenMessagesPanel(
                open: state.messagesOpen,
                onClose: ui.closeMessages,
              ),
            ),

            // The bookmarks side panel slides in from the right when open.
            BlocBuilder<FullscreenUiCubit, FullscreenUiState>(
              buildWhen: (a, b) => a.bookmarksOpen != b.bookmarksOpen,
              builder: (context, state) => FullscreenBookmarksPanel(
                open: state.bookmarksOpen,
                onClose: ui.closeBookmarks,
              ),
            ),

            // The soundboard side panel — same strip as the two above, and the
            // cubit keeps only one of them open at a time.
            BlocBuilder<FullscreenUiCubit, FullscreenUiState>(
              buildWhen: (a, b) => a.soundboardOpen != b.soundboardOpen,
              builder: (context, state) => FullscreenSoundboardPanel(
                open: state.soundboardOpen,
                onClose: ui.closeSoundboard,
              ),
            ),
          ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "X is writing…" as a translucent pill at the bottom-left of the fullscreen
/// video, mirroring the floating chat. Pointer-transparent and self-hides when
/// nobody is typing.
class _FloatingTyping extends StatelessWidget {
  const _FloatingTyping();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SafeArea(
        child: Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 44),
            child: BlocBuilder<WatchCubit, WatchState>(
              buildWhen: (a, b) => a.typingUsers != b.typingUsers,
              builder: (context, state) {
                final names = state.typingUsers.values
                    .where((n) => n.trim().isNotEmpty)
                    .toList();
                if (names.isEmpty) return const SizedBox.shrink();
                final label =
                    '${names.join(', ')} ${context.tr(TranslationKeys.writing)}';
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.42),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Side of the round floating buttons, and the gap they keep from the edges of
/// the screen and from each other.
const fullscreenToggleSize = 38.0;
const fullscreenToggleMargin = 8.0;

/// Top-left of a floating button before the user drags it. Both start in the
/// top corner of the start side (left in English, right in Arabic): [slot] 0 is
/// at the edge, [slot] 1 right beside it, away from the edge. Kept inside
/// [area].
Offset fullscreenToggleDefault(Size area, {required bool rtl, required int slot}) {
  const step = fullscreenToggleSize + fullscreenToggleMargin;
  final maxX = math.max(fullscreenToggleMargin, area.width - fullscreenToggleSize - fullscreenToggleMargin);
  final inset = math.min(fullscreenToggleMargin + slot * step, maxX);
  return Offset(rtl ? maxX + fullscreenToggleMargin - inset : inset, fullscreenToggleMargin);
}

/// A round toggle button with a panel that opens while [expanded]; the button
/// can be dragged anywhere in [area] and stays there (kept on this phone).
///
/// The panel opens toward the side with more room: beside the button (left or
/// right) by default, or above/below it with [below] true. A button on the
/// right half opens leftward, one on the bottom half opens upward.
class _FloatingToggle extends StatefulWidget {
  const _FloatingToggle({
    required this.storageKey,
    required this.area,
    required this.startSlot,
    required this.expanded,
    required this.collapsedIcon,
    required this.onTap,
    required this.panelBuilder,
    this.below = false,
  });

  final String storageKey;
  final Size area;

  /// Place in the top corner before the user moves it; see
  /// [fullscreenToggleDefault].
  final int startSlot;
  final bool expanded;
  final IconData collapsedIcon;
  final VoidCallback onTap;

  /// Builds the panel; gets the room left beside / above / below the button.
  final Widget Function(Size room) panelBuilder;

  /// Open the panel above/below the button instead of beside it.
  final bool below;

  @override
  State<_FloatingToggle> createState() => _FloatingToggleState();
}

class _FloatingToggleState extends State<_FloatingToggle> {
  static const _size = fullscreenToggleSize;
  static const _margin = fullscreenToggleMargin;

  /// Top-left of the button as a fraction of the area; null = not moved yet.
  Offset? _pos;

  @override
  void initState() {
    super.initState();
    final saved = sl<KeyValueStorage>().getString(widget.storageKey)?.split(',');
    if (saved != null && saved.length == 2) {
      final x = double.tryParse(saved[0]);
      final y = double.tryParse(saved[1]);
      if (x != null && y != null) _pos = Offset(x, y);
    }
  }

  Offset _topLeft(BuildContext context) {
    final w = widget.area.width;
    final h = widget.area.height;
    final maxX = math.max(_margin, w - _size - _margin);
    final maxY = math.max(_margin, h - _size - _margin);
    final pos = _pos;
    if (pos == null) {
      final rtl = Directionality.of(context) == TextDirection.rtl;
      return fullscreenToggleDefault(widget.area, rtl: rtl, slot: widget.startSlot);
    }
    return Offset(
      (pos.dx * w).clamp(_margin, maxX),
      (pos.dy * h).clamp(_margin, maxY),
    );
  }

  void _drag(BuildContext context, DragUpdateDetails d) {
    final at = _topLeft(context) + d.delta;
    setState(() => _pos = Offset(at.dx / widget.area.width, at.dy / widget.area.height));
  }

  void _save() {
    final pos = _pos;
    if (pos == null) return;
    sl<KeyValueStorage>().setString(
      widget.storageKey,
      '${pos.dx.toStringAsFixed(4)},${pos.dy.toStringAsFixed(4)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.area.width;
    final h = widget.area.height;
    final at = _topLeft(context);
    // Open toward the side with more room.
    final onRight = at.dx + _size / 2 > w / 2;
    final onBottom = at.dy + _size / 2 > h / 2;
    final upward = widget.below && onBottom;

    final button = GestureDetector(
      onPanUpdate: (d) => _drag(context, d),
      onPanEnd: (_) => _save(),
      child: Material(
        color: widget.expanded
            ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.9)
            : Colors.black.withValues(alpha: 0.45),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(
              widget.expanded ? Icons.close_rounded : widget.collapsedIcon,
              size: 22,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );

    // Room left for the panel in the direction it opens.
    final room = Size(
      widget.below
          ? w
          : math.max(80.0, (onRight ? at.dx : w - at.dx - _size) - 10 - _margin),
      widget.below
          ? math.max(120.0, (upward ? at.dy : h - at.dy - _size) - 10 - _margin)
          : h,
    );
    final reveal = AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment(onRight ? 1 : -1, upward ? 1 : -1),
      child: !widget.expanded
          ? const SizedBox.shrink()
          : Padding(
              padding: widget.below
                  ? EdgeInsets.only(top: upward ? 0 : 10, bottom: upward ? 10 : 0)
                  : EdgeInsets.only(left: onRight ? 0 : 10, right: onRight ? 10 : 0),
              child: widget.panelBuilder(room),
            ),
    );

    // The button stays the first child, so a drag that crosses the middle of
    // the screen keeps going; the direction flips instead. Physical left/right,
    // so Arabic and English behave the same way.
    final Widget content = widget.below
        ? Column(
            mainAxisSize: MainAxisSize.min,
            verticalDirection: upward ? VerticalDirection.up : VerticalDirection.down,
            crossAxisAlignment: onRight ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            textDirection: TextDirection.ltr,
            children: [button, reveal],
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            textDirection: onRight ? TextDirection.rtl : TextDirection.ltr,
            crossAxisAlignment: onBottom ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [button, reveal],
          );

    // Anchor the button's corner so the panel grows away from it.
    return Positioned(
      left: onRight ? null : at.dx,
      right: onRight ? w - at.dx - _size : null,
      top: onBottom ? null : at.dy,
      bottom: onBottom ? h - at.dy - _size : null,
      child: content,
    );
  }
}

/// The vertical view's "save offline" button on the fullscreen dark circle;
/// nothing when this room's video cannot be saved.
class _FullscreenDownload extends StatelessWidget {
  const _FullscreenDownload();

  @override
  Widget build(BuildContext context) {
    final room = context.select<WatchCubit, Room?>((c) => c.state.room);
    if (room == null || !sl<CacheManager>().canCache(room)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 10),
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.45),
          shape: BoxShape.circle,
        ),
        child: IconTheme.merge(
          data: const IconThemeData(color: Colors.white, size: 20),
          child: const FittedBox(child: DownloadButton()),
        ),
      ),
    );
  }
}
