import 'dart:convert';
import 'dart:ui' show Color;

/// An event theme (Admin → Themes on the site): colours, particles and moving
/// characters. It is data only; the app draws it with its own engine
/// (event_effects.dart), the same way the website does.
///
/// The engine knows a fixed set of words. A word it does not know (from a
/// newer theme file) is skipped, never an error:
///   particles: fall | rise | twinkle     character: cross | float | swing | peek
class EventTheme {
  const EventTheme({
    required this.key,
    this.dark,
    this.light,
    this.particles = const [],
    this.character,
    this.moreCharacters = const [],
  });

  final String key;
  final EventPalette? dark;
  final EventPalette? light;
  final List<EventParticles> particles;
  final EventCharacter? character;

  /// Further characters, each with its own timing.
  final List<EventCharacter> moreCharacters;

  /// Every character, the main one first, with its place in the theme file
  /// (a later one first shows a little later).
  List<(int, EventCharacter)> get characters => [
    if (character != null) (0, character!),
    for (final (i, c) in moreCharacters.indexed) (i + 1, c),
  ];

  bool get hasEffects =>
      particles.isNotEmpty || character != null || moreCharacters.isNotEmpty;

  EventPalette? palette(bool isDark) => isDark ? dark : light;

  /// Null when [json] is not a theme this app can read.
  static EventTheme? fromJson(Object? json) {
    if (json is! Map) return null;
    final key = json['key'];
    if (key is! String || key.isEmpty) return null;
    final colors = json['colors'];
    final particles = <EventParticles>[];
    final list = json['particles'];
    if (list is List) {
      for (final item in list.take(4)) {
        final group = EventParticles.fromJson(item);
        if (group != null) particles.add(group);
      }
    }
    final more = json['moreCharacters'];
    return EventTheme(
      key: key,
      moreCharacters: more is List
          ? more
                .take(2)
                .map(EventCharacter.fromJson)
                .whereType<EventCharacter>()
                .toList()
          : const [],
      dark: colors is Map ? EventPalette.fromJson(colors['dark']) : null,
      light: colors is Map ? EventPalette.fromJson(colors['light']) : null,
      particles: particles,
      character: EventCharacter.fromJson(json['character']),
    );
  }

  static EventTheme? decode(String? text) {
    if (text == null || text.isEmpty) return null;
    try {
      return fromJson(jsonDecode(text));
    } on FormatException {
      return null;
    }
  }
}

Color? _hex(Object? value) {
  if (value is! String || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value))
    return null;
  return Color(0xFF000000 | int.parse(value.substring(1), radix: 16));
}

double _num(Object? value, double min, double max, double fallback) {
  if (value is! num || !value.isFinite) return fallback;
  return value.toDouble().clamp(min, max);
}

(double, double) _range(
  Object? value,
  double min,
  double max,
  (double, double) fallback,
) {
  if (value is num) {
    final v = _num(value, min, max, fallback.$1);
    return (v, v);
  }
  if (value is! List || value.length != 2) return fallback;
  final a = _num(value[0], min, max, fallback.$1),
      b = _num(value[1], min, max, fallback.$2);
  return a <= b ? (a, b) : (b, a);
}

/// The colours a theme may change; a missing one keeps the app's own.
class EventPalette {
  const EventPalette({
    this.accent,
    this.accentAlt,
    this.onAccent,
    this.background,
    this.surface,
    this.surface2,
    this.border,
    this.text,
    this.textDim,
  });

  final Color? accent,
      accentAlt,
      onAccent,
      background,
      surface,
      surface2,
      border,
      text,
      textDim;

  static EventPalette? fromJson(Object? json) {
    if (json is! Map) return null;
    final palette = EventPalette(
      accent: _hex(json['accent']),
      accentAlt: _hex(json['accentAlt']),
      onAccent: _hex(json['onAccent']),
      background: _hex(json['background']),
      surface: _hex(json['surface']),
      surface2: _hex(json['surface2']),
      border: _hex(json['border']),
      text: _hex(json['text']),
      textDim: _hex(json['textDim']),
    );
    return palette.isEmpty ? null : palette;
  }

  bool get isEmpty => [
    accent,
    accentAlt,
    onAccent,
    background,
    surface,
    surface2,
    border,
    text,
    textDim,
  ].every((c) => c == null);
}

/// The SVG texts in [value], at most [max] of them.
List<String> _svgList(Object? value, int max, int maxChars) {
  if (value is! List) return const [];
  return value
      .whereType<String>()
      .where((s) => s.trimLeft().startsWith('<svg') && s.length <= maxChars)
      .take(max)
      .toList();
}

enum ParticleKind { fall, rise, twinkle }

/// One group of particles, drawn from [pictures] (small SVGs) or, when there
/// are none, from [glyphs] (characters tinted with [colors]). Sizes in logical
/// pixels; [speed] in % of the screen height per second; [sway] in % of the
/// screen width; [spin] in degrees per second.
class EventParticles {
  const EventParticles({
    required this.kind,
    required this.glyphs,
    this.pictures = const [],
    required this.colors,
    required this.count,
    required this.size,
    required this.speed,
    required this.sway,
    required this.spin,
    required this.opacity,
  });

  final ParticleKind kind;
  final List<String> glyphs;
  final List<String> pictures;
  final List<Color> colors;
  final int count;
  final (double, double) size, speed, opacity;
  final double sway, spin;

  static EventParticles? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = ParticleKind.values
        .where((k) => k.name == json['kind'])
        .firstOrNull;
    if (kind == null) return null;
    final pictures = _svgList(json['pictures'], 8, 8000);
    final glyphs = json['glyphs'];
    final shown = pictures.isNotEmpty || glyphs is! List
        ? const <String>[]
        : glyphs
              .whereType<String>()
              .where((g) => g.trim().isNotEmpty && g.length <= 8)
              .take(8)
              .toList();
    if (shown.isEmpty && pictures.isEmpty) return null;
    final colors = json['colors'];
    return EventParticles(
      kind: kind,
      glyphs: shown,
      pictures: pictures,
      colors: colors is List
          ? colors.map(_hex).whereType<Color>().take(6).toList()
          : const [],
      count: _num(json['count'], 1, 60, 12).round(),
      size: _range(json['size'], 2, 96, (10, 22)),
      speed: _range(json['speed'], 0.5, 60, (5, 12)),
      sway: _num(json['sway'], 0, 20, 2),
      spin: _num(json['spin'], 0, 360, 0),
      opacity: _range(json['opacity'], 0.05, 1, (0.4, 0.9)),
    );
  }
}

enum CharacterMotion { cross, float, swing, peek }

/// What a character lets fall on each visit: one of [pictures], from the point
/// [from] of its own picture ((0, 0) top left, (1, 1) bottom right, drawn
/// facing right). [size]: the picture's width in % of the character's.
class EventDrops {
  const EventDrops({
    required this.pictures,
    required this.from,
    required this.size,
  });

  final List<String> pictures;
  final (double, double) from;
  final double size;

  static EventDrops? fromJson(Object? json) {
    if (json is! Map) return null;
    final pictures = _svgList(json['pictures'], 8, 8000);
    if (pictures.isEmpty) return null;
    final from = json['from'];
    return EventDrops(
      pictures: pictures,
      from: from is List && from.length == 2
          ? (_num(from[0], 0, 1, 0.5), _num(from[1], 0, 1, 0.5))
          : (0.5, 0.5),
      size: _num(json['size'], 2, 50, 8),
    );
  }
}

/// A character of the theme: one or more SVG pictures ([frames], played at
/// [fps]) that the engine moves. [width] in % of the screen's shorter side;
/// shown for [duration] seconds every [every].
class EventCharacter {
  const EventCharacter({
    required this.frames,
    this.fps = 8,
    required this.width,
    required this.motion,
    required this.bottomLane,
    required this.every,
    required this.duration,
    this.drops,
  });

  final EventDrops? drops;
  final List<String> frames;
  final double fps, width, every, duration;
  final CharacterMotion motion;
  final bool bottomLane;

  static EventCharacter? fromJson(Object? json) {
    if (json is! Map) return null;
    final motion = CharacterMotion.values
        .where((m) => m.name == json['motion'])
        .firstOrNull;
    var frames = _svgList(json['frames'], 12, 80000);
    if (frames.isEmpty) frames = _svgList([json['svg']], 1, 80000);
    if (frames.isEmpty || motion == null) return null;
    return EventCharacter(
      frames: frames,
      fps: _num(json['fps'], 1, 20, 8),
      width: _num(json['width'], 8, 100, 28),
      motion: motion,
      bottomLane: json['lane'] == 'bottom',
      every: _num(json['every'], 5, 600, 30),
      duration: _num(json['duration'], 3, 60, 12),
      drops: EventDrops.fromJson(json['drops']),
    );
  }
}
