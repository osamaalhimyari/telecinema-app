import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '/features/ai/presentation/moby_everywhere.dart'
    show mobyFullscreenRoute;
import 'event_theme.dart';
import 'event_theme_service.dart';

/// True for a page the effects stay off entirely: the fullscreen video, and
/// pages opened as a player (a TV channel, a downloaded video).
bool effectsHiddenOn(Route<dynamic>? top) {
  if (top == null || top is PopupRoute || top.settings is Page) return false;
  final name = top.settings.name;
  return name == null || name == mobyFullscreenRoute;
}

/// Marks a part of the screen the event theme's effects never draw over: the
/// room's video. Wrap the widget that shows the picture.
class NoEffectsZone extends StatefulWidget {
  const NoEffectsZone({super.key, required this.child});

  final Widget child;

  /// The zones on screen now.
  static final _zones = <_NoEffectsZoneState>{};

  /// The screen areas to keep clean, given the route on top of the navigator
  /// ([top]): a zone counts when its page is on top, or under a sheet, menu
  /// or dialog (the page still shows around it).
  static List<Rect> rects(Route<dynamic>? top) {
    final out = <Rect>[];
    for (final zone in _zones) {
      final rect = zone._rect(top);
      if (rect != null) out.add(rect);
    }
    return out;
  }

  @override
  State<NoEffectsZone> createState() => _NoEffectsZoneState();
}

class _NoEffectsZoneState extends State<NoEffectsZone> {
  Route<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    NoEffectsZone._zones.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    NoEffectsZone._zones.remove(this);
    super.dispose();
  }

  Rect? _rect(Route<dynamic>? top) {
    if (!mounted) return null;
    if (top != null && top != _route && top is! PopupRoute) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty)
      return null;
    return (box.localToGlobal(Offset.zero) & box.size).inflate(1);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Draws the active event theme's particles and characters over every page.
/// The layer never takes a touch, leaves [NoEffectsZone]s clean, and is off
/// entirely while [hidden] says so (the fullscreen video and other players).
class EventEffects extends StatefulWidget {
  const EventEffects({
    super.key,
    required this.service,
    required this.child,
    this.top,
    this.hidden,
  });

  final EventThemeService service;
  final Widget child;

  /// The route on top of the app's navigator, when known.
  final ValueListenable<Route<dynamic>?>? top;

  /// True for a route the effects must not show on at all.
  final bool Function(Route<dynamic>? top)? hidden;

  /// The drawing layer, for tests.
  static const layerKey = ValueKey('event-effects-layer');

  @override
  State<EventEffects> createState() => _EventEffectsState();
}

class _EventEffectsState extends State<EventEffects>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _frame = ValueNotifier<int>(0);
  final _engine = EffectsEngine();
  Duration _last = Duration.zero;

  /// Enough for drifting flakes, and half the work of every frame.
  static const _step = Duration(milliseconds: 33);

  @override
  void initState() {
    super.initState();
    widget.service.addListener(_themeChanged);
    widget.top?.addListener(_sync);
    _engine.setTheme(widget.service.theme);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void dispose() {
    widget.service.removeListener(_themeChanged);
    widget.top?.removeListener(_sync);
    _ticker.dispose();
    _frame.dispose();
    _engine.dispose();
    super.dispose();
  }

  void _themeChanged() {
    _engine.setTheme(widget.service.theme);
    _sync();
    if (mounted) setState(() {});
  }

  bool get _on {
    final theme = widget.service.theme;
    if (theme == null || !theme.hasEffects) return false;
    // "Remove animations" in the phone's accessibility settings.
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return false;
    return !(widget.hidden?.call(widget.top?.value) ?? false);
  }

  /// Runs the clock only while there is something to draw.
  void _sync() {
    if (!mounted) return;
    final on = _on;
    if (on && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!on && _ticker.isActive) {
      _ticker.stop();
      _frame.value++;
    }
  }

  void _tick(Duration elapsed) {
    if (elapsed - _last < _step) return;
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _engine.advance(dt.clamp(0, 0.1));
    _frame.value++;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (widget.service.theme?.hasEffects ?? false)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  key: EventEffects.layerKey,
                  painter: _EffectsPainter(
                    engine: _engine,
                    repaint: _frame,
                    on: () => _on,
                    holes: () => NoEffectsZone.rects(widget.top?.value),
                    light: Theme.of(context).brightness == Brightness.light,
                    ratio: MediaQuery.devicePixelRatioOf(context),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _EffectsPainter extends CustomPainter {
  _EffectsPainter({
    required this.engine,
    required Listenable repaint,
    required this.on,
    required this.holes,
    required this.light,
    required this.ratio,
  }) : super(repaint: repaint);

  final EffectsEngine engine;
  final bool Function() on;
  final List<Rect> Function() holes;
  final bool light;
  final double ratio;

  @override
  void paint(Canvas canvas, Size size) {
    if (!on() || size.isEmpty) return;
    // Nothing over the video: cut its area out before anything is drawn.
    final keep = holes();
    if (keep.isNotEmpty) {
      var open = Path()..addRect(Offset.zero & size);
      for (final rect in keep) {
        open = Path.combine(
          PathOperation.difference,
          open,
          Path()..addRect(rect),
        );
      }
      canvas.clipPath(open);
    }
    engine.paint(canvas, size, light: light, ratio: ratio);
  }

  @override
  bool shouldRepaint(_EffectsPainter old) =>
      old.light != light || old.ratio != ratio || old.engine != engine;
}

class _Particle {
  _Particle({
    required this.kind,
    required this.glyph,
    required this.picture,
    required this.color,
    required this.x,
    required this.y,
    required this.size,
    required this.speed,
    required this.sway,
    required this.spin,
    required this.alpha,
    required this.phase,
  });

  final ParticleKind kind;
  final String glyph;

  /// The SVG text this particle is drawn from, or null for a [glyph].
  final String? picture;
  final Color color;
  double x, y;
  final double size, speed, sway, spin, alpha, phase;
}

/// One character of the theme: its frames in order, and each one drawn once
/// at the size it is shown ([images], made again when the size changes).
class _Hero {
  _Hero(this.order, this.character);

  /// Its place in the theme file: 0 for the main character.
  final int order;
  final EventCharacter character;
  List<PictureInfo> frames = const [];
  Size size = Size.zero;
  final images = <int, ui.Image>{};
  int imagesWidth = 0;

  void dispose() {
    for (final image in images.values) {
      image.dispose();
    }
    images.clear();
    for (final frame in frames) {
      frame.picture.dispose();
    }
    frames = const [];
  }
}

/// The same moves as the website's engine (public/js/event_theme.js). Kept
/// apart from the widget so its timing and positions can be tested.
class EffectsEngine {
  EffectsEngine({math.Random? random}) : _random = random ?? math.Random();

  final math.Random _random;
  EventTheme? _theme;
  final _particles = <_Particle>[];
  Size _builtFor = Size.zero;
  double _clock = 0;

  /// Glyph pictures, drawn once each (text is slow to lay out every frame).
  final _sprites = <String, ui.Image>{};

  /// The small pictures of the theme (particles, and what a character lets
  /// fall), by their SVG text.
  final _shapes = <String, PictureInfo>{};

  final _heroes = <_Hero>[];
  int _heroLoad = 0;

  /// Another gift, at another moment, every time the app is opened.
  late final double _salt = _random.nextDouble() * 100;

  double get clock => _clock;
  int get particleCount => _particles.length;
  bool get heroReady => _heroes.any((h) => h.frames.isNotEmpty);

  void setTheme(EventTheme? theme) {
    if (identical(theme, _theme)) return;
    _theme = theme;
    _particles.clear();
    _builtFor = Size.zero;
    _clock = 0;
    _clearPictures();
    final load = ++_heroLoad;
    if (theme == null) return;
    // Plain SVG pictures: flutter_svg draws shapes only, it runs nothing.
    final small = {
      for (final g in theme.particles) ...g.pictures,
      for (final (_, c) in theme.characters) ...?c.drops?.pictures,
    };
    for (final svg in small) {
      vg.loadPicture(SvgStringLoader(svg), null).then((info) {
        if (load != _heroLoad) return info.picture.dispose();
        _shapes[svg] = info;
      }, onError: (Object _) {});
    }
    for (final (order, character) in theme.characters) {
      final hero = _Hero(order, character);
      _heroes.add(hero);
      // A character shows once every frame is ready, so it never skips one.
      Future.wait([
        for (final svg in character.frames)
          vg.loadPicture(SvgStringLoader(svg), null),
      ]).then((frames) {
        if (load != _heroLoad) {
          for (final frame in frames) {
            frame.picture.dispose();
          }
          return;
        }
        hero.frames = frames;
        hero.size = frames.first.size;
      }, onError: (Object _) {});
    }
  }

  void dispose() {
    _heroLoad++;
    _clearPictures();
  }

  void _clearPictures() {
    for (final image in _sprites.values) {
      image.dispose();
    }
    _sprites.clear();
    for (final info in _shapes.values) {
      info.picture.dispose();
    }
    _shapes.clear();
    for (final hero in _heroes) {
      hero.dispose();
    }
    _heroes.clear();
  }

  static double _mix((double, double) range, double t) =>
      range.$1 + (range.$2 - range.$1) * t;

  /// Fewer particles on a small screen: the same look, and a cooler phone.
  static int countFor(int count, Size size) => math.max(
    1,
    (count * (size.width * size.height / 600000).clamp(0.5, 1.0)).round(),
  );

  void _build(Size size) {
    _builtFor = size;
    _particles.clear();
    for (final group in _theme?.particles ?? const <EventParticles>[]) {
      final drawn = group.pictures.isNotEmpty;
      for (var i = 0; i < countFor(group.count, size); i++) {
        // One "depth" per particle: a near one is bigger, faster and clearer,
        // a far one small, slow and faint. That is what makes snow look real.
        final depth = math.pow(_random.nextDouble(), 1.6).toDouble();
        _particles.add(
          _Particle(
            kind: group.kind,
            glyph: drawn
                ? ''
                : group.glyphs[_random.nextInt(group.glyphs.length)],
            picture: drawn
                ? group.pictures[_random.nextInt(group.pictures.length)]
                : null,
            color: group.colors.isEmpty
                ? Colors.white
                : group.colors[_random.nextInt(group.colors.length)],
            x: _random.nextDouble(),
            y: _random.nextDouble(),
            size: _mix(group.size, depth),
            speed: _mix(group.speed, depth) / 100,
            sway: group.sway / 100 * (0.5 + depth),
            spin:
                group.spin *
                math.pi /
                180 *
                (_random.nextBool() ? 1 : -1) *
                (0.5 + _random.nextDouble() * 0.5),
            alpha: _mix(group.opacity, depth),
            phase: _random.nextDouble() * math.pi * 2,
          ),
        );
      }
    }
  }

  void advance(double dt) {
    _clock += dt;
    for (final p in _particles) {
      if (p.kind == ParticleKind.fall) {
        p.y += p.speed * dt;
        if (p.y > 1.06) {
          p.y = -0.06;
          p.x = _random.nextDouble();
        }
      } else if (p.kind == ParticleKind.rise) {
        p.y -= p.speed * dt;
        if (p.y < -0.06) {
          p.y = 1.06;
          p.x = _random.nextDouble();
        }
      }
    }
  }

  /// [info] drawn once into an image [width] logical pixels wide.
  static ui.Image _raster(PictureInfo info, double width, double ratio) {
    final scale = width * ratio / info.size.width;
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..scale(scale)
      ..drawPicture(info.picture);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      math.max(1, (info.size.width * scale).ceil()),
      math.max(1, (info.size.height * scale).ceil()),
    );
    picture.dispose();
    return image;
  }

  /// The particle's picture, or null while its SVG is still loading.
  ui.Image? _sprite(_Particle p, bool light, double ratio) {
    // Sizes are grouped by 2 px so a theme makes a handful of pictures.
    final size = math.max(2.0, (p.size / 2).round() * 2.0);
    final svg = p.picture;
    if (svg != null) {
      final info = _shapes[svg];
      if (info == null || info.size.isEmpty) return null;
      final id = '${identityHashCode(svg)}|$size';
      return _sprites[id] ??= _raster(info, size, ratio);
    }
    final id = '${p.glyph}|${p.color.toARGB32()}|$size|$light';
    final cached = _sprites[id];
    if (cached != null) return cached;
    final painter = TextPainter(
      text: TextSpan(
        text: p.glyph,
        style: TextStyle(
          fontSize: size,
          color: p.color,
          height: 1,
          // On a light page a pale flake needs an edge to be seen.
          shadows: light
              ? const [Shadow(color: Color(0x59000000), blurRadius: 3)]
              : null,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final box = math.max(painter.width, painter.height) + 8;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(ratio);
    painter.paint(
      canvas,
      Offset((box - painter.width) / 2, (box - painter.height) / 2),
    );
    painter.dispose();
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (box * ratio).ceil(),
      (box * ratio).ceil(),
    );
    picture.dispose();
    return _sprites[id] = image;
  }

  static double _seeded(int n, double salt) {
    final x = math.sin(n * 127.1 + salt * 311.7) * 43758.5453;
    return x - x.floorToDouble();
  }

  /// Which visit [hero] is on at [clock] and how many seconds into it (below
  /// zero: still away), or null before its first one. First shown 3 seconds
  /// in (a further character, [order] 1 or 2, 6 seconds after the one before
  /// it), then for `duration` every `every`.
  static ({int n, double into})? _visit(
    EventCharacter hero,
    double clock,
    int order,
  ) {
    final cycle = hero.every + hero.duration;
    final at = clock + hero.every - 3 - order * 6;
    if (at < 0) return null;
    final n = (at / cycle).floor();
    return (n: n, into: at - n * cycle - hero.every);
  }

  /// Where the character is at [clock] on a screen of [size], or null while
  /// it is away.
  static ({Rect rect, double angle, bool flip, bool pivotTop})? heroAt(
    EventCharacter hero,
    double clock,
    Size size,
    double ratioHW, {
    int order = 0,
  }) {
    final visit = _visit(hero, clock, order);
    if (visit == null || visit.into < 0) return null;
    return _place(
      hero,
      visit.n,
      visit.into / hero.duration,
      clock,
      size,
      ratioHW,
    );
  }

  static double _widthOf(EventCharacter hero, Size size) =>
      (hero.width / 100 * math.min(size.width, size.height)).clamp(40.0, 560.0);

  /// The part (0..1) of visit [n] at which [hero] lets its picture go: a
  /// random moment of the middle half, and for a crossing character one at
  /// which its point `drops.from` is on the screen (a wide character on a
  /// narrow screen is partly outside for most of its way).
  static double letGoAt(EventCharacter hero, int n, Size size, double salt) {
    var lo = 0.25, hi = 0.75;
    final drops = hero.drops;
    if (drops != null && hero.motion == CharacterMotion.cross) {
      final w = _widthOf(hero, size);
      final edge = math.max(10.0, w * drops.size / 100);
      final before = w * (1 - drops.from.$1);
      lo = (before + edge) / (size.width + 2 * w);
      hi = (size.width + before - edge) / (size.width + 2 * w);
      final inner = (hi - lo) * 0.15;
      lo += inner;
      hi -= inner;
    }
    return lo + (hi - lo) * _seeded(n, 5 + salt);
  }

  /// What the character let fall, at [clock]: the centre, width, turn and
  /// number of the picture, or null when nothing is in the air. One picture a
  /// visit, let go at [letGoAt] from the point `drops.from`; it keeps a
  /// little of the character's speed and falls off the bottom of the screen.
  /// [salt] makes another choice every launch.
  static ({Offset center, double side, double turn, int picture})? dropAt(
    EventCharacter hero,
    double clock,
    Size size,
    double ratioHW, {
    int order = 0,
    double salt = 0,
  }) {
    final drops = hero.drops;
    final visit = _visit(hero, clock, order);
    if (drops == null || visit == null) return null;
    final cycle = hero.every + hero.duration;
    // This visit's, else the one of the visit before, still in the air.
    for (final (n, since) in [
      (visit.n, visit.into),
      (visit.n - 1, visit.into + cycle),
    ]) {
      if (n < 0) continue;
      final let = letGoAt(hero, n, size, salt) * hero.duration;
      final s = since - let;
      if (s < 0) continue;
      final at = _place(hero, n, let / hero.duration, 0, size, ratioHW);
      final side = math.max(10.0, at.rect.width * drops.size / 100);
      final y =
          at.rect.top +
          drops.from.$2 * at.rect.height +
          0.35 * size.height * s * s;
      if (y - side > size.height) continue;
      final speed = hero.motion == CharacterMotion.cross
          ? (size.width + 2 * at.rect.width) /
                hero.duration *
                (at.flip ? -1 : 1) *
                0.45
          : 0.0;
      final x =
          at.rect.left +
          (at.flip ? 1 - drops.from.$1 : drops.from.$1) * at.rect.width +
          speed * (1 - math.exp(-1.6 * s)) / 1.6;
      return (
        center: Offset(x, y),
        side: side,
        turn: (_seeded(n, 7 + salt) - 0.5) * 5 * s,
        picture:
            (_seeded(n, 6 + salt) * drops.pictures.length).floor() %
            drops.pictures.length,
      );
    }
    return null;
  }

  /// Where [hero] is on visit [n], [p] (0..1) of the way through it.
  static ({Rect rect, double angle, bool flip, bool pivotTop}) _place(
    EventCharacter hero,
    int n,
    double p,
    double clock,
    Size size,
    double ratioHW,
  ) {
    final sw = size.width, sh = size.height;
    final w = _widthOf(hero, size);
    final h = w * ratioHW;
    double seeded(int salt) => _seeded(n, salt.toDouble());

    double ease(double v) => v <= 0 ? 0 : (v >= 1 ? 1 : v * v * (3 - 2 * v));
    var x = 0.0, y = 0.0, angle = 0.0;
    var flip = false, pivotTop = false;
    switch (hero.motion) {
      case CharacterMotion.cross:
        final leftward = n.isOdd;
        final travel = -w + p * (sw + 2 * w);
        x = leftward ? sw - travel - w : travel;
        flip = leftward;
        final base = hero.bottomLane ? sh - h - 12 : math.max(8.0, sh * 0.08);
        y = base + math.sin(p * math.pi * 6) * h * 0.12;
        angle = math.sin(p * math.pi * 6 + 1.2) * 0.05;
      case CharacterMotion.float:
        x =
            (0.1 + 0.8 * seeded(1)) * (sw - w) +
            math.sin(p * math.pi * 4) * sw * 0.04;
        y = sh + h * 0.1 - p * (sh + h * 1.2);
        angle = math.sin(p * math.pi * 4 + 0.6) * 0.1;
      case CharacterMotion.swing:
        x = (0.12 + 0.76 * seeded(2)) * (sw - w);
        final shown = math.min(ease(p / 0.12), ease((1 - p) / 0.12));
        y = -h + shown * h;
        angle = math.sin(clock * 2.6) * 0.17 * shown;
        pivotTop = true;
      case CharacterMotion.peek:
        x = (0.1 + 0.8 * seeded(3)) * (sw - w);
        final up = math.min(ease(p / 0.15), ease((1 - p) / 0.15));
        y = sh - up * h * 0.85;
        angle = math.sin(clock * 2.2) * 0.06 * up;
    }
    return (
      rect: Rect.fromLTWH(x, y, w, h),
      angle: angle,
      flip: flip,
      pivotTop: pivotTop,
    );
  }

  void paint(
    Canvas canvas,
    Size size, {
    required bool light,
    required double ratio,
  }) {
    final theme = _theme;
    if (theme == null) return;
    if (size != _builtFor) _build(size);
    final paint = Paint()..filterQuality = FilterQuality.low;
    for (final p in _particles) {
      var alpha = p.alpha;
      if (p.kind == ParticleKind.twinkle)
        alpha *= 0.5 + 0.5 * math.sin(_clock * p.speed * 12 + p.phase);
      final image = _sprite(p, light, ratio);
      if (image == null) continue;
      final side = image.width / ratio;
      final x = (p.x + math.sin(_clock * 0.8 + p.phase) * p.sway) * size.width;
      final y = p.y * size.height;
      paint.color = Color.fromRGBO(255, 255, 255, alpha.clamp(0, 1));
      canvas.save();
      canvas.translate(x, y);
      if (p.spin != 0) canvas.rotate(_clock * p.spin + p.phase);
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromCenter(
          center: Offset.zero,
          width: side,
          height: image.height / ratio,
        ),
        paint,
      );
      canvas.restore();
    }

    for (final hero in _heroes) {
      _paintHero(canvas, size, hero, ratio);
    }
  }

  void _paintHero(Canvas canvas, Size size, _Hero hero, double ratio) {
    if (hero.frames.isEmpty || hero.size.isEmpty) return;
    final c = hero.character;
    final ratioHW = hero.size.height / hero.size.width;
    // What it let fall, behind it, so it comes out from behind it.
    final drop = dropAt(
      c,
      _clock,
      size,
      ratioHW,
      order: hero.order,
      salt: _salt,
    );
    final info = drop == null ? null : _shapes[c.drops!.pictures[drop.picture]];
    if (drop != null && info != null && !info.size.isEmpty) {
      final side = drop.side.roundToDouble();
      final image = _sprites['drop|${identityHashCode(info)}|$side'] ??=
          _raster(info, side, ratio);
      canvas.save();
      canvas.translate(drop.center.dx, drop.center.dy);
      canvas.rotate(drop.turn);
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromCenter(
          center: Offset.zero,
          width: drop.side,
          height: drop.side * info.size.height / info.size.width,
        ),
        Paint()..filterQuality = FilterQuality.medium,
      );
      canvas.restore();
    }
    final at = heroAt(c, _clock, size, ratioHW, order: hero.order);
    if (at == null) return;
    final rect = at.rect;
    canvas.save();
    canvas.translate(
      rect.left + rect.width / 2,
      at.pivotTop ? rect.top : rect.top + rect.height / 2,
    );
    canvas.rotate(at.angle);
    if (at.flip) canvas.scale(-1, 1);
    canvas.translate(-rect.width / 2, at.pivotTop ? 0 : -rect.height / 2);
    // The frames play by the clock, so the legs keep their pace at any rate.
    final index = (_clock * c.fps).floor() % hero.frames.length;
    final pixels = (rect.width * ratio).round();
    if (pixels != hero.imagesWidth) {
      for (final image in hero.images.values) {
        image.dispose();
      }
      hero.images.clear();
      hero.imagesWidth = pixels;
    }
    final frame = hero.images[index] ??= _raster(
      hero.frames[index],
      rect.width,
      ratio,
    );
    canvas.drawImageRect(
      frame,
      Rect.fromLTWH(0, 0, frame.width.toDouble(), frame.height.toDouble()),
      Offset.zero & rect.size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
  }
}
