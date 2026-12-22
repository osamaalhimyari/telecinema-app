import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/core/shared/user_avatar.dart';
import '/features/groups/presentation/widgets/person_avatar.dart';
import '../../domain/entities/room_extras.dart';
import '../bloc/watch_cubit.dart';
import '../bloc/watch_state.dart';

/// Raised-hand amber.
const Color kHandColor = Color(0xFFFBBF24);

/// Portrait variant — a compact icon button for the in-room control row.
/// Amber while my hand is up.
class HandRaiseButton extends StatelessWidget {
  const HandRaiseButton({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WatchCubit, WatchState>(
      buildWhen: (a, b) => a.hands != b.hands,
      builder: (context, _) {
        final cubit = context.read<WatchCubit>();
        final up = cubit.myHandUp;
        return IconButton(
          tooltip: context.tr(up ? TranslationKeys.lowerHand : TranslationKeys.raiseHand),
          isSelected: up,
          onPressed: cubit.toggleHand,
          icon: Icon(up ? Icons.back_hand_rounded : Icons.back_hand_outlined),
          color: up ? kHandColor : null,
        );
      },
    );
  }
}

/// Fullscreen variant — a 38×38 circle matching the other fullscreen buttons.
class FullscreenHandButton extends StatelessWidget {
  const FullscreenHandButton({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WatchCubit, WatchState>(
      buildWhen: (a, b) => a.hands != b.hands,
      builder: (context, _) {
        final cubit = context.read<WatchCubit>();
        final up = cubit.myHandUp;
        return Tooltip(
          message: context.tr(up ? TranslationKeys.lowerHand : TranslationKeys.raiseHand),
          child: GestureDetector(
            onTap: cubit.toggleHand,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: up ? kHandColor : Colors.black.withValues(alpha: 0.45),
                shape: BoxShape.circle,
              ),
              child: Icon(
                up ? Icons.back_hand_rounded : Icons.back_hand_outlined,
                size: 19,
                color: up ? Colors.black87 : Colors.white,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Small pill shown while any hands are up: a hand icon + up to 3 avatars
/// (and "+n" for the rest). Pointer-transparent.
class HandsChip extends StatelessWidget {
  const HandsChip({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: BlocBuilder<WatchCubit, WatchState>(
        buildWhen: (a, b) => a.hands != b.hands,
        builder: (context, state) {
          final hands = state.hands;
          if (hands.isEmpty) return const SizedBox.shrink();
          final shown = hands.take(3).toList();
          const size = 20.0;
          const step = 14.0;
          return Semantics(
            label: context.tr(TranslationKeys.handsUp),
            child: Container(
              padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 8, 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.back_hand_rounded, color: kHandColor, size: 15),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: step * (shown.length - 1) + size,
                    height: size,
                    child: Stack(
                      children: [
                        for (var i = 0; i < shown.length; i++)
                          PositionedDirectional(
                            start: step * i,
                            child: _ringed(shown[i], size),
                          ),
                      ],
                    ),
                  ),
                  if (hands.length > shown.length) ...[
                    const SizedBox(width: 5),
                    Text(
                      '+${hands.length - shown.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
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

  Widget _ringed(RaisedHand h, double size) => Container(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: Colors.black54, width: 1),
    ),
    child: PersonAvatar(name: h.name, url: h.avatarUrl, size: size - 2),
  );
}

/// "X raised a hand" banners inside the player (visible in fullscreen too).
/// Each lingers ~5 s and fades. The alert sound + haptic is played once by the
/// cubit, not here (both the room and fullscreen stacks can be mounted).
class HandAlerts extends StatefulWidget {
  const HandAlerts({super.key, required this.stream});

  final Stream<RaisedHand> stream;

  @override
  State<HandAlerts> createState() => _HandAlertsState();
}

class _HandAlertsState extends State<HandAlerts> {
  static const _maxVisible = 2;
  final _items = <_HandPill>[];
  StreamSubscription<RaisedHand>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.stream.listen(_add);
  }

  void _add(RaisedHand h) {
    if (!mounted) return;
    setState(() {
      _items.removeWhere((p) => p.hand.id == h.id);
      _items.add(_HandPill(key: UniqueKey(), hand: h, onDone: _remove));
      if (_items.length > _maxVisible) _items.removeAt(0);
    });
  }

  void _remove(Key key) {
    if (mounted) setState(() => _items.removeWhere((p) => p.key == key));
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: SafeArea(
        child: Align(
          // Below the join/leave pills and the fullscreen top bar.
          alignment: const Alignment(0, -0.45),
          child: Column(mainAxisSize: MainAxisSize.min, children: _items),
        ),
      ),
    );
  }
}

class _HandPill extends StatefulWidget {
  const _HandPill({required super.key, required this.hand, required this.onDone});

  final RaisedHand hand;
  final void Function(Key key) onDone;

  @override
  State<_HandPill> createState() => _HandPillState();
}

class _HandPillState extends State<_HandPill> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5000),
  )..forward();

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone(widget.key!);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double get _opacity {
    final t = _c.value;
    if (t < 0.05) return t / 0.05;
    if (t > 0.9) return (1 - t) / 0.1;
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.hand;
    final name = h.name.trim().isEmpty ? '?' : h.name.trim();
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) => Opacity(opacity: _opacity.clamp(0.0, 1.0), child: child),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsetsDirectional.fromSTEB(6, 5, 12, 5),
        constraints: const BoxConstraints(maxWidth: 320),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: kHandColor.withValues(alpha: 0.7)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PersonAvatar(name: name, url: h.avatarUrl, size: 24),
            const SizedBox(width: 8),
            Flexible(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$name ',
                      style: TextStyle(
                        color: userColorFor(name),
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    TextSpan(
                      text: context.tr(TranslationKeys.handRaised),
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.back_hand_rounded, color: kHandColor, size: 16),
          ],
        ),
      ),
    );
  }
}
