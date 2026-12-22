import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

import '/features/groups/presentation/widgets/person_avatar.dart';
import '../../domain/entities/draw_event.dart';
import '../../domain/entities/presence_user.dart';
import '../bloc/draw_mode/draw_mode_cubit.dart' show hexToColor;

/// Renders the room's ephemeral drawings over the video. Strokes arrive segment
/// by segment via [stream] (both relayed strokes and this device's local echo);
/// each line appears as it's drawn, lingers once finished, then fades out
/// **in place** — static, never drifting (unlike [FloatingReactions]).
///
/// Each *remote* sender's newest stroke carries a small badge at its pen tip —
/// their avatar (or coloured initial) ringed in the stroke colour plus a name
/// pill — so everyone can tell who is drawing. It stays inside the player box
/// and fades with the stroke. Never shown for this device's own strokes.
///
/// Render-only: wrapped in [IgnorePointer] so it never blocks the video or the
/// drawing canvas above it.
class DrawingOverlay extends StatefulWidget {
  const DrawingOverlay({super.key, required this.stream, this.userLookup});

  final Stream<DrawEvent> stream;

  /// Resolves a sender's socket id to the presence entry (name + avatar).
  final PresenceUser? Function(String socketId)? userLookup;

  @override
  State<DrawingOverlay> createState() => _DrawingOverlayState();
}

class _DrawingOverlayState extends State<DrawingOverlay> with SingleTickerProviderStateMixin {
  /// Active strokes keyed by `senderId:strokeId`.
  final Map<String, _Stroke> _strokes = {};
  late final Ticker _ticker = createTicker(_onTick);
  StreamSubscription<DrawEvent>? _sub;

  /// How long a finished stroke stays solid, then how long it fades.
  static const _lingerMs = 1800;
  static const _fadeMs = 800;

  /// Safety: an unfinished stroke (its `done` segment was lost) is dropped after
  /// this so it can't linger forever.
  static const _maxAliveMs = 10000;

  @override
  void initState() {
    super.initState();
    _sub = widget.stream.listen(_onEvent);
  }

  void _onEvent(DrawEvent e) {
    if (!mounted || e.strokeId.isEmpty) return;
    final stroke = _strokes.putIfAbsent(
      e.key,
      () => _Stroke(hexToColor(e.color), senderId: e.id, name: e.name),
    );
    stroke.points.addAll(e.points);
    if (e.done) stroke.doneAt ??= DateTime.now();
    if (!_ticker.isActive) _ticker.start();
    setState(() {});
  }

  void _onTick(Duration _) {
    final now = DateTime.now();
    _strokes.removeWhere((_, s) {
      if (s.doneAt != null) return now.difference(s.doneAt!).inMilliseconds > _lingerMs + _fadeMs;
      return now.difference(s.createdAt).inMilliseconds > _maxAliveMs;
    });
    if (_strokes.isEmpty) _ticker.stop();
    setState(() {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  /// The newest visible stroke of every remote sender (one badge each).
  List<_Stroke> _badgeStrokes(DateTime now) {
    final newest = <String, _Stroke>{};
    for (final s in _strokes.values) {
      if (s.senderId.isEmpty || s.senderId == 'me' || s.points.isEmpty) continue;
      if (strokeOpacity(s.doneAt, now) <= 0) continue;
      final prev = newest[s.senderId];
      if (prev == null || s.createdAt.isAfter(prev.createdAt)) newest[s.senderId] = s;
    }
    return newest.values.toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final badges = _badgeStrokes(now);
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          return Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                size: Size.infinite,
                painter: _StrokePainter(List.of(_strokes.values), now),
              ),
              if (size.isFinite)
                for (final s in badges)
                  Positioned.fill(
                    child: CustomSingleChildLayout(
                      delegate: _BadgeLayout(
                        Offset(s.points.last.dx * size.width, s.points.last.dy * size.height),
                      ),
                      child: Opacity(
                        opacity: strokeOpacity(s.doneAt, now),
                        child: _DrawerBadge(
                          stroke: s,
                          user: widget.userLookup?.call(s.senderId),
                        ),
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

/// Places the badge just above-and-after the pen tip, clamped so it always
/// stays fully inside the player box.
class _BadgeLayout extends SingleChildLayoutDelegate {
  _BadgeLayout(this.tip);

  final Offset tip;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) {
    final maxX = (size.width - child.width).clamp(0.0, double.infinity);
    final maxY = (size.height - child.height).clamp(0.0, double.infinity);
    var y = tip.dy - child.height - 6;
    if (y < 0) y = tip.dy + 10; // no room above: drop it below the tip
    return Offset((tip.dx + 8).clamp(0.0, maxX), y.clamp(0.0, maxY));
  }

  @override
  bool shouldRelayout(_BadgeLayout old) => old.tip != tip;
}

/// ~24px avatar ringed in the stroke colour + a small dark name pill.
class _DrawerBadge extends StatelessWidget {
  const _DrawerBadge({required this.stroke, this.user});

  final _Stroke stroke;
  final PresenceUser? user;

  static const _maxChars = 18;

  @override
  Widget build(BuildContext context) {
    final raw = stroke.name.trim().isNotEmpty ? stroke.name.trim() : (user?.name ?? '').trim();
    final chars = raw.characters;
    final name = chars.length > _maxChars ? '${chars.take(_maxChars - 1)}…' : raw;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(color: stroke.color, shape: BoxShape.circle),
          child: PersonAvatar(name: raw.isEmpty ? '?' : raw, url: user?.avatarUrl, size: 22),
        ),
        if (name.isNotEmpty) ...[
          const SizedBox(width: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              name,
              maxLines: 1,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Shared stroke fade: solid while drawing and for [_kLingerMs] after it ends,
/// then fades out over [_kFadeMs].
const _kLingerMs = 1800;
const _kFadeMs = 800;

double strokeOpacity(DateTime? doneAt, DateTime now) {
  if (doneAt == null) return 1;
  final e = now.difference(doneAt).inMilliseconds;
  if (e <= _kLingerMs) return 1;
  return (1 - (e - _kLingerMs) / _kFadeMs).clamp(0.0, 1.0);
}

class _Stroke {
  _Stroke(this.color, {required this.senderId, required this.name});

  final Color color;

  /// Sender socket id (`'me'` for this device's own echo).
  final String senderId;
  final String name;
  final List<Offset> points = []; // normalized 0..1
  final DateTime createdAt = DateTime.now();
  DateTime? doneAt;
}

class _StrokePainter extends CustomPainter {
  _StrokePainter(this.strokes, this.now);

  final List<_Stroke> strokes;
  final DateTime now;

  double _opacity(_Stroke s) => strokeOpacity(s.doneAt, now);

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      if (s.points.isEmpty) continue;
      final opacity = _opacity(s);
      if (opacity <= 0) continue;
      final paint = Paint()
        ..color = s.color.withValues(alpha: opacity)
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke
        ..isAntiAlias = true;

      Offset scale(Offset p) => Offset(p.dx * size.width, p.dy * size.height);

      if (s.points.length == 1) {
        // A tap with no drag — render a dot.
        canvas.drawCircle(scale(s.points.first), 2.4, paint..style = PaintingStyle.fill);
        continue;
      }
      final path = Path()..moveTo(scale(s.points.first).dx, scale(s.points.first).dy);
      for (var i = 1; i < s.points.length; i++) {
        final p = scale(s.points[i]);
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_StrokePainter old) => true;
}
