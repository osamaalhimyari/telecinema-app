import 'dart:math' as math;

import '/features/event_theme/event_effects.dart';
import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../bloc/camera/camera_cubit.dart';
import '../bloc/camera/camera_state.dart';
import '../bloc/chat_divider/chat_divider_cubit.dart';
import '../bloc/chat_divider/chat_divider_state.dart';

/// Id of my own camera in the area, the menus and [CameraState.big].
const myCameraId = 'me';

// ---------------------------------------------------------------------------
// Buttons (the room's control row)
// ---------------------------------------------------------------------------

/// Turns my camera on / off. Separate from the mic. Hidden when the site has
/// cameras off.
class CameraButton extends StatelessWidget {
  const CameraButton({super.key, this.fullscreen = false});

  /// The round, dark style of the fullscreen side stack.
  final bool fullscreen;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CameraCubit, CameraState>(
      buildWhen: (a, b) => a.allowed != b.allowed || a.myOn != b.myOn || a.starting != b.starting,
      builder: (context, s) {
        if (!s.allowed) return const SizedBox.shrink();
        final cubit = context.read<CameraCubit>();
        final icon = s.starting
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(s.myOn ? Icons.videocam_rounded : Icons.videocam_off_outlined, size: fullscreen ? 20 : null);
        final tip = context.tr(s.myOn ? TranslationKeys.cameraTurnOff : TranslationKeys.cameraTurnOn);
        if (fullscreen) {
          return _RoundButton(active: s.myOn, tooltip: tip, onTap: cubit.toggleMine, child: icon);
        }
        return IconButton(
          tooltip: tip,
          onPressed: cubit.toggleMine,
          color: s.myOn ? context.semantic.success : null,
          icon: icon,
        );
      },
    );
  }
}

/// Hides / shows the chat box (portrait), so the cameras can take its space.
class ChatToggleButton extends StatelessWidget {
  const ChatToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ChatDividerCubit, ChatDividerState>(
      buildWhen: (a, b) => a.chatHidden != b.chatHidden,
      builder: (context, d) => IconButton(
        tooltip: context.tr(d.chatHidden ? TranslationKeys.chatShow : TranslationKeys.chatHide),
        onPressed: context.read<ChatDividerCubit>().toggleChat,
        icon: Icon(d.chatHidden ? Icons.chat_bubble_outline_rounded : Icons.speaker_notes_off_outlined),
      ),
    );
  }
}

/// Cameras fill the room (the movie in a small window), or back. Shown while
/// any camera is on.
class FullCallButton extends StatelessWidget {
  const FullCallButton({super.key, this.fullscreen = false});

  final bool fullscreen;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CameraCubit, CameraState>(
      buildWhen: (a, b) => a.anyOn != b.anyOn,
      builder: (context, cams) {
        if (!cams.anyOn) return const SizedBox.shrink();
        return BlocBuilder<ChatDividerCubit, ChatDividerState>(
          buildWhen: (a, b) => a.fullCall != b.fullCall,
          builder: (context, d) {
            final divider = context.read<ChatDividerCubit>();
            final tip = context.tr(d.fullCall ? TranslationKeys.cameraBackToMovie : TranslationKeys.cameraFullCall);
            final icon = Icon(d.fullCall ? Icons.close_fullscreen_rounded : Icons.grid_view_rounded, size: fullscreen ? 20 : null);
            void tap() => divider.setFullCall(!d.fullCall);
            if (fullscreen) return _RoundButton(active: d.fullCall, tooltip: tip, onTap: tap, child: icon);
            return IconButton(tooltip: tip, onPressed: tap, icon: icon);
          },
        );
      },
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.active, required this.tooltip, required this.onTap, required this.child});

  final bool active;
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? context.colors.primary.withValues(alpha: 0.9) : Colors.black.withValues(alpha: 0.45),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Center(child: IconTheme.merge(data: const IconThemeData(color: Colors.white), child: child)),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tiles
// ---------------------------------------------------------------------------

/// One camera: the picture, its name, and the touch actions (tap = menu,
/// double tap = big / normal, hold and drag = take it out of the group).
class CameraTileView extends StatelessWidget {
  const CameraTileView({super.key, required this.id, this.draggable = true});

  /// A remote camera's socket id, or [myCameraId].
  final String id;
  final bool draggable;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CameraCubit>();
    final tile = BlocBuilder<CameraCubit, CameraState>(
      buildWhen: (a, b) =>
          a.previewVersion != b.previewVersion ||
          a.myOn != b.myOn ||
          a.cameras.where((c) => c.id == id).firstOrNull != b.cameras.where((c) => c.id == id).firstOrNull,
      builder: (context, s) {
        final me = id == myCameraId;
        final remote = me ? null : s.cameras.where((c) => c.id == id).firstOrNull;
        if (!me && remote == null) return const SizedBox.shrink();
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ColoredBox(
            color: Colors.black,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Center(child: me ? _MyPreview(controller: cubit.controller) : _RemotePicture(tile: remote!)),
                PositionedDirectional(
                  start: 6,
                  bottom: 4,
                  end: 6,
                  child: Text(
                    me ? context.tr(TranslationKeys.cameraYou) : remote!.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      shadows: [Shadow(blurRadius: 3)],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    // A camera is a picture too: the event theme's effects stay off it.
    final touch = NoEffectsZone(
      child: GestureDetector(
        onTap: () => showCameraMenu(context, id),
        onDoubleTap: () => cubit.toggleBig(id),
        child: tile,
      ),
    );
    if (!draggable || id == myCameraId) return touch;
    return LayoutBuilder(
      builder: (context, box) => LongPressDraggable<String>(
        data: id,
        feedback: SizedBox(
          width: 120,
          height: 90,
          child: Material(type: MaterialType.transparency, child: Opacity(opacity: 0.85, child: tile)),
        ),
        childWhenDragging: const SizedBox.shrink(),
        onDragEnd: (details) {
          final screen = MediaQuery.sizeOf(context);
          cubit.float(id, Offset(details.offset.dx / screen.width, details.offset.dy / screen.height));
        },
        child: touch,
      ),
    );
  }
}

class _RemotePicture extends StatelessWidget {
  const _RemotePicture({required this.tile});

  final CameraTile tile;

  @override
  Widget build(BuildContext context) {
    final texture = tile.textureId;
    if (texture == null) {
      return const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white54));
    }
    return AspectRatio(
      aspectRatio: tile.aspect,
      child: RotatedBox(quarterTurns: (tile.rotation ~/ 90) % 4, child: Texture(textureId: texture)),
    );
  }
}

class _MyPreview extends StatelessWidget {
  const _MyPreview({required this.controller});

  final CameraController? controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c == null || !c.value.isInitialized) {
      return const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white54));
    }
    return CameraPreview(c);
  }
}

/// Tap on a camera: its actions.
Future<void> showCameraMenu(BuildContext context, String id) {
  final cubit = context.read<CameraCubit>();
  final s = cubit.state;
  final me = id == myCameraId;
  final floating = s.floating.containsKey(id);
  final big = s.big == id;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) {
      Widget item(IconData icon, String key, VoidCallback onTap, {Color? color}) => ListTile(
        leading: Icon(icon, color: color),
        title: Text(sheet.tr(key), style: color == null ? null : TextStyle(color: color)),
        onTap: () {
          Navigator.of(sheet).pop();
          onTap();
        },
      );
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (me) item(Icons.cameraswitch_rounded, TranslationKeys.cameraSwitch, cubit.switchLens),
            if (!floating)
              item(
                big ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded,
                big ? TranslationKeys.cameraNormalSize : TranslationKeys.cameraMakeBig,
                () => cubit.toggleBig(id),
              ),
            if (floating) item(Icons.grid_view_rounded, TranslationKeys.cameraReturn, () => cubit.dock(id)),
            if (!me) item(Icons.visibility_off_outlined, TranslationKeys.cameraHide, () => cubit.hide(id)),
            if (me)
              item(Icons.videocam_off_outlined, TranslationKeys.cameraTurnOff, cubit.stopMine, color: sheet.colors.error),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

// ---------------------------------------------------------------------------
// The camera area
// ---------------------------------------------------------------------------

/// The cameras that are in the group (not hidden, not dragged out), mine first.
List<String> groupedCameraIds(CameraState s) => [
  if (s.myOn || s.starting) myCameraId,
  for (final c in s.visible)
    if (!s.floating.containsKey(c.id)) c.id,
];

/// A row of small cameras (portrait with the chat open).
class CameraStrip extends StatelessWidget {
  const CameraStrip({super.key, this.height = 112});

  final double height;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CameraCubit, CameraState>(
      buildWhen: (a, b) =>
          groupedCameraIds(a).join() != groupedCameraIds(b).join() || a.hidden.length != b.hidden.length,
      builder: (context, s) {
        final ids = groupedCameraIds(s);
        if (ids.isEmpty && s.hidden.isEmpty) return const SizedBox.shrink();
        return _DockTarget(
          child: SizedBox(
            height: height,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              children: [
                for (final id in ids)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: SizedBox(width: (height - 8) * 4 / 3, child: CameraTileView(id: id)),
                  ),
                if (s.hidden.isNotEmpty) Center(child: HiddenCamerasChip(count: s.hidden.length)),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The cameras filling a space (portrait with the chat hidden, the side of
/// the horizontal view, a full call). The big camera, if any, takes most of it.
class CameraGrid extends StatelessWidget {
  const CameraGrid({super.key, this.padding = const EdgeInsets.all(6)});

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CameraCubit, CameraState>(
      buildWhen: (a, b) =>
          groupedCameraIds(a).join() != groupedCameraIds(b).join() ||
          a.hidden.length != b.hidden.length ||
          a.big != b.big,
      builder: (context, s) {
        final ids = groupedCameraIds(s);
        return _DockTarget(
          child: Padding(
            padding: padding,
            child: Column(
              children: [
                Expanded(child: ids.isEmpty ? const SizedBox.shrink() : _layout(ids, s.big)),
                if (s.hidden.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: HiddenCamerasChip(count: s.hidden.length),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _layout(List<String> ids, String? big) {
    if (big != null && ids.contains(big) && ids.length > 1) {
      final others = [for (final id in ids) if (id != big) id];
      return LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth > box.maxHeight;
          final small = [
            for (final id in others)
              Padding(
                padding: const EdgeInsets.all(3),
                child: AspectRatio(aspectRatio: 4 / 3, child: CameraTileView(id: id)),
              ),
          ];
          return Flex(
            direction: wide ? Axis.horizontal : Axis.vertical,
            children: [
              Expanded(child: Padding(padding: const EdgeInsets.all(3), child: CameraTileView(id: big))),
              SizedBox(
                width: wide ? math.min(box.maxWidth * 0.28, 160) : null,
                height: wide ? null : math.min(box.maxHeight * 0.28, 110),
                child: ListView(scrollDirection: wide ? Axis.vertical : Axis.horizontal, children: small),
              ),
            ],
          );
        },
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        // As many columns as keep each camera closest to 4:3.
        var best = 1;
        var bestScore = double.infinity;
        for (var cols = 1; cols <= ids.length; cols++) {
          final rows = (ids.length / cols).ceil();
          final ratio = (box.maxWidth / cols) / (box.maxHeight / rows);
          final score = (math.log(ratio / (4 / 3))).abs();
          if (score < bestScore) {
            bestScore = score;
            best = cols;
          }
        }
        final rows = (ids.length / best).ceil();
        return Column(
          children: [
            for (var r = 0; r < rows; r++)
              Expanded(
                child: Row(
                  children: [
                    for (var c = 0; c < best; c++)
                      Expanded(
                        child: r * best + c < ids.length
                            ? Padding(padding: const EdgeInsets.all(3), child: CameraTileView(id: ids[r * best + c]))
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Dropping a dragged-out camera here puts it back in the group.
class _DockTarget extends StatelessWidget {
  const _DockTarget({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DragTarget<String>(
      onAcceptWithDetails: (d) => context.read<CameraCubit>().dock(d.data),
      builder: (context, candidates, _) => DecoratedBox(
        decoration: BoxDecoration(
          border: candidates.isEmpty ? null : Border.all(color: context.colors.primary, width: 2),
          borderRadius: BorderRadius.circular(10),
        ),
        child: child,
      ),
    );
  }
}

/// "Hidden (2)": shows the hidden cameras again.
class HiddenCamerasChip extends StatelessWidget {
  const HiddenCamerasChip({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      avatar: const Icon(Icons.visibility_outlined, size: 16),
      label: Text(context.tr(TranslationKeys.cameraHidden).replaceAll('{count}', '$count')),
      onPressed: context.read<CameraCubit>().showHidden,
    );
  }
}

/// Cameras taken out of the group, floating where they were dropped. Drag to
/// move, tap for the menu.
class FloatingCameras extends StatelessWidget {
  const FloatingCameras({super.key});

  static const _size = Size(120, 90);

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CameraCubit, CameraState>(
      buildWhen: (a, b) => a.floating != b.floating || a.hidden != b.hidden,
      builder: (context, s) {
        if (s.floating.isEmpty) return const SizedBox.shrink();
        final cubit = context.read<CameraCubit>();
        return LayoutBuilder(
          builder: (context, box) {
            final screen = MediaQuery.sizeOf(context);
            return Stack(
              children: [
                for (final f in s.floating.entries)
                  Positioned(
                    left: (f.value.dx * screen.width).clamp(0.0, math.max(0.0, box.maxWidth - _size.width)),
                    top: (f.value.dy * screen.height).clamp(0.0, math.max(0.0, box.maxHeight - _size.height)),
                    width: _size.width,
                    height: _size.height,
                    child: GestureDetector(
                      onPanUpdate: (d) {
                        final at = cubit.state.floating[f.key];
                        if (at == null) return;
                        cubit.float(
                          f.key,
                          Offset(at.dx + d.delta.dx / screen.width, at.dy + d.delta.dy / screen.height),
                        );
                      },
                      child: Material(
                        elevation: 6,
                        borderRadius: BorderRadius.circular(10),
                        color: Colors.black,
                        child: CameraTileView(id: f.key, draggable: false),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Shows the camera messages (full, off, permission, failed) once each.
class CameraNotices extends StatelessWidget {
  const CameraNotices({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return BlocListener<CameraCubit, CameraState>(
      listenWhen: (a, b) => a.noticeSeq != b.noticeSeq && b.notice != CameraNotice.none,
      listener: (context, s) {
        final key = switch (s.notice) {
          CameraNotice.full => TranslationKeys.cameraFullMessage,
          CameraNotice.off => TranslationKeys.cameraOffMessage,
          CameraNotice.permission => TranslationKeys.cameraPermissionMessage,
          _ => TranslationKeys.cameraFailedMessage,
        };
        context.showSnack(context.tr(key).replaceAll('{max}', '${s.max}'));
      },
      child: child,
    );
  }
}

// ---------------------------------------------------------------------------
// Horizontal (fullscreen) view
// ---------------------------------------------------------------------------

/// The fullscreen movie beside the cameras: half each at first, the line
/// between them can be dragged, the camera side can be hidden, and a full
/// call gives the cameras most of the width. The movie keeps all its own
/// buttons and emojis, so the cameras never cover them.
class CameraSplitView extends StatefulWidget {
  const CameraSplitView({super.key, required this.movie});

  final Widget movie;

  @override
  State<CameraSplitView> createState() => _CameraSplitViewState();
}

class _CameraSplitViewState extends State<CameraSplitView> {
  /// The camera side's share of the width.
  double _share = 0.5;

  /// The cameras can shrink to a tenth of the width, leaving the movie the rest.
  static const _minShare = 0.1;
  bool _sideHidden = false;

  static const _handle = 16.0;

  @override
  Widget build(BuildContext context) {
    final camerasOn = context.select<CameraCubit, bool>((c) => c.state.anyOn);
    final fullCall = context.select<ChatDividerCubit, bool>((c) => c.state.fullCall);
    final count = context.select<CameraCubit, int>((c) => groupedCameraIds(c.state).length + c.state.hidden.length);
    final rtl = Directionality.of(context) == TextDirection.rtl;

    if (!camerasOn || (_sideHidden && !fullCall)) {
      return Stack(
        fit: StackFit.expand,
        children: [
          widget.movie,
          if (camerasOn)
            SafeArea(
              child: Align(
                alignment: AlignmentDirectional.bottomEnd,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: ActionChip(
                    avatar: const Icon(Icons.videocam_rounded, size: 16),
                    label: Text(context.tr(TranslationKeys.cameraShowHere).replaceAll('{count}', '$count')),
                    onPressed: () => setState(() => _sideHidden = false),
                  ),
                ),
              ),
            ),
          const Positioned.fill(child: FloatingCameras()),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final share = fullCall ? 0.72 : _share.clamp(_minShare, 0.7);
        final sideWidth = (box.maxWidth - _handle) * share;
        return Stack(
          fit: StackFit.expand,
          children: [
            Row(
              children: [
                Expanded(child: widget.movie),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: fullCall
                      ? null
                      : (d) => setState(() {
                          // Dragging toward the cameras makes them smaller.
                          final delta = (rtl ? -d.delta.dx : d.delta.dx) / box.maxWidth;
                          _share = (_share - delta).clamp(_minShare, 0.7);
                        }),
                  child: SizedBox(
                    width: _handle,
                    child: ColoredBox(
                      color: const Color(0xFF111111),
                      child: Center(
                        child: Container(
                          width: 4,
                          height: 44,
                          decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: sideWidth,
                  child: ColoredBox(
                    color: Colors.black,
                    child: SafeArea(
                      left: rtl,
                      right: !rtl,
                      child: Column(
                        children: [
                          Row(
                            children: [
                              const FullCallButton(),
                              const Spacer(),
                              if (!fullCall)
                                IconButton(
                                  tooltip: context.tr(TranslationKeys.cameraHideSide),
                                  color: Colors.white70,
                                  onPressed: () => setState(() => _sideHidden = true),
                                  icon: Icon(rtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded),
                                ),
                            ],
                          ),
                          const Expanded(child: CameraGrid()),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const Positioned.fill(child: FloatingCameras()),
          ],
        );
      },
    );
  }
}
