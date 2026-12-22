import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '/core/extensions/context_extensions.dart';

/// How Moby feels right now. The face changes with it.
enum MobyMood {
  /// Waiting: floats a little and blinks.
  idle,

  /// The user is writing to it: wide eyes, antenna pulsing.
  listening,

  /// Working on an answer: eyes look left and right.
  thinking,

  /// It has an answer: smiling eyes and mouth.
  happy,

  /// It could not answer: low eyes and a frown.
  sad,
}

/// Moby's face: a small robot head, drawn in code (no image file), that
/// floats, blinks and changes expression with [mood]. Colours come from the
/// theme.
class MobyFace extends StatefulWidget {
  const MobyFace({super.key, this.mood = MobyMood.idle, this.size = 40});

  final MobyMood mood;
  final double size;

  @override
  State<MobyFace> createState() => _MobyFaceState();
}

class _MobyFaceState extends State<MobyFace> with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );

  /// The face stands still when the phone asks for no animations.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      _clock.stop();
      _clock.value = 0.2; // eyes open
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _clock,
          builder: (_, _) => CustomPaint(
            painter: MobyFacePainter(
              t: _clock.value,
              mood: widget.mood,
              head: colors.primary,
              visor: colors.onPrimary,
              light: Color.lerp(colors.primary, Colors.white, 0.45)!,
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints one frame of the face. [t] runs 0→1 every four seconds.
class MobyFacePainter extends CustomPainter {
  const MobyFacePainter({
    required this.t,
    required this.mood,
    required this.head,
    required this.visor,
    required this.light,
  });

  final double t;
  final MobyMood mood;
  final Color head;
  final Color visor;
  final Color light;

  /// How open the eyes are at [t] (1 = open, 0 = shut): two quick blinks in
  /// every loop.
  static double eyeOpen(double t) {
    for (final at in const [0.46, 0.93]) {
      final d = (t - at).abs();
      if (d < 0.03) return d / 0.03;
    }
    return 1;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final wave = math.sin(2 * math.pi * t);
    // Happy bounces more, sad hangs lower, the rest floats gently.
    final dy = switch (mood) {
      MobyMood.happy => -0.05 * s * math.sin(4 * math.pi * t).abs(),
      MobyMood.sad => 0.03 * s,
      _ => 0.025 * s * wave,
    };
    final cx = size.width / 2;
    final cy = size.height / 2 + 0.07 * s + dy;

    final headPaint = Paint()..color = head;
    final lightPaint = Paint()..color = light;
    final glowPaint = Paint()
      ..color = light.withValues(alpha: 0.55)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 0.05 * s);

    // Antenna: a stem and a light that pulses (faster when listening or thinking).
    final beats = switch (mood) {
      MobyMood.listening => 6,
      MobyMood.thinking => 8,
      _ => 2,
    };
    final pulse = 0.5 + 0.5 * math.sin(beats * math.pi * t);
    final tip = Offset(cx, cy - 0.42 * s);
    canvas.drawLine(
      Offset(cx, cy - 0.3 * s),
      tip,
      Paint()
        ..color = head
        ..strokeWidth = 0.045 * s
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(tip, (0.05 + 0.035 * pulse) * s, glowPaint);
    canvas.drawCircle(tip, 0.045 * s, lightPaint);

    // Ears and head.
    for (final side in const [-1.0, 1.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx + side * 0.41 * s, cy), width: 0.08 * s, height: 0.2 * s),
          Radius.circular(0.04 * s),
        ),
        headPaint,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: 0.76 * s, height: 0.6 * s),
        Radius.circular(0.2 * s),
      ),
      headPaint,
    );
    // Visor: the dark screen the face shows on.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: 0.6 * s, height: 0.42 * s),
        Radius.circular(0.13 * s),
      ),
      Paint()..color = visor,
    );

    final stroke = Paint()
      ..color = light
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.05 * s
      ..strokeCap = StrokeCap.round;
    final eyeY = cy - 0.05 * s;
    final look = mood == MobyMood.thinking ? 0.05 * s * math.sin(4 * math.pi * t) : 0.0;

    for (final side in const [-1.0, 1.0]) {
      final eye = Offset(cx + side * 0.14 * s + look, eyeY);
      switch (mood) {
        case MobyMood.happy:
          // Smiling eyes: two arches.
          canvas.drawArc(Rect.fromCenter(center: eye, width: 0.14 * s, height: 0.13 * s), math.pi, math.pi, false, stroke);
        case MobyMood.sad:
          // Low eyes: the inner end sits higher than the outer end.
          canvas.drawLine(
            eye + Offset(side * 0.06 * s, 0.035 * s),
            eye + Offset(-side * 0.06 * s, -0.025 * s),
            stroke,
          );
        case MobyMood.thinking:
          canvas.drawCircle(eye, 0.05 * s, glowPaint);
          canvas.drawCircle(eye, 0.04 * s, lightPaint);
        case MobyMood.idle || MobyMood.listening:
          final wide = mood == MobyMood.listening;
          final h = (wide ? 0.19 : 0.15) * s * math.max(0.12, eyeOpen(t));
          final rect = Rect.fromCenter(center: eye, width: (wide ? 0.11 : 0.09) * s, height: h);
          final shape = RRect.fromRectAndRadius(rect, Radius.circular(0.05 * s));
          canvas.drawRRect(shape.inflate(0.015 * s), glowPaint);
          canvas.drawRRect(shape, lightPaint);
      }
    }

    // Mouth.
    final mouth = Offset(cx, cy + 0.11 * s);
    switch (mood) {
      case MobyMood.happy:
        canvas.drawArc(Rect.fromCenter(center: mouth - Offset(0, 0.03 * s), width: 0.2 * s, height: 0.12 * s), 0, math.pi, false, stroke);
      case MobyMood.sad:
        canvas.drawArc(Rect.fromCenter(center: mouth + Offset(0, 0.03 * s), width: 0.16 * s, height: 0.09 * s), math.pi, math.pi, false, stroke);
      case MobyMood.thinking:
        canvas.drawCircle(mouth, 0.028 * s, stroke..strokeWidth = 0.035 * s);
      case MobyMood.listening:
        canvas.drawCircle(mouth, 0.02 * s, lightPaint);
      case MobyMood.idle:
        canvas.drawLine(mouth - Offset(0.05 * s, 0), mouth + Offset(0.05 * s, 0), stroke..strokeWidth = 0.04 * s);
    }
  }

  @override
  bool shouldRepaint(MobyFacePainter old) =>
      old.t != t || old.mood != mood || old.head != head || old.visor != visor || old.light != light;
}

/// The floating Moby button: the face in a round button. It looks up while
/// its sheet is open.
class MobyButton extends StatefulWidget {
  const MobyButton({super.key, required this.onPressed, required this.tooltip});

  /// Opens the helper; the face listens until the returned future ends.
  final Future<void> Function() onPressed;
  final String tooltip;

  @override
  State<MobyButton> createState() => _MobyButtonState();
}

class _MobyButtonState extends State<MobyButton> {
  bool _open = false;

  Future<void> _tap() async {
    if (_open) return;
    setState(() => _open = true);
    try {
      await widget.onPressed();
    } finally {
      if (mounted) setState(() => _open = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: Material(
        color: context.colors.surfaceContainerHigh,
        shape: CircleBorder(side: BorderSide(color: context.colors.outlineVariant)),
        elevation: 4,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _tap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: MobyFace(mood: _open ? MobyMood.listening : MobyMood.idle, size: 44),
          ),
        ),
      ),
    );
  }
}
