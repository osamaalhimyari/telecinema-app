import 'package:equatable/equatable.dart';

/// How hard one pulse of a vibration is felt. Maps onto Flutter's
/// `HapticFeedback` methods, so no VIBRATE permission is required and the whole
/// thing is a harmless no-op on web/desktop.
enum HapticStrength { light, medium, heavy, selection, vibrate }

/// Parses the server's strength string, defaulting to the plain buzz for
/// anything unrecognized (a newer server could add one this build lacks).
HapticStrength hapticStrengthFrom(String? raw) {
  switch (raw) {
    case 'light':
      return HapticStrength.light;
    case 'medium':
      return HapticStrength.medium;
    case 'heavy':
      return HapticStrength.heavy;
    case 'selection':
      return HapticStrength.selection;
    default:
      return HapticStrength.vibrate;
  }
}

/// One buzz: fire [strength] at [at] milliseconds after the reaction lands.
class VibrationPulse extends Equatable {
  const VibrationPulse({required this.at, this.strength = HapticStrength.vibrate});

  final int at;
  final HapticStrength strength;

  @override
  List<Object?> get props => [at, strength];
}

/// A named pulse pattern — one *type of vibration* ("Heartbeat", "Shiver").
class VibrationPattern extends Equatable {
  const VibrationPattern({
    required this.slug,
    required this.name,
    required this.pulses,
  });

  final String slug;
  final String name;
  final List<VibrationPulse> pulses;

  bool get isEmpty => pulses.isEmpty;

  @override
  List<Object?> get props => [slug, name, pulses];
}

/// One entry in the reaction catalogue.
class CatalogEmoji extends Equatable {
  const CatalogEmoji({
    required this.emoji,
    this.category,
    this.group,
    this.enabled = true,
    this.isDefault = false,
  });

  final String emoji;

  /// Section heading in the picker. Null falls under "Other".
  final String? category;

  /// Slug of the [VibrationPattern] this emoji fires, or null for silent.
  final String? group;

  /// Hidden from the palette when false — but still vibrates if the viewer
  /// picks it from their own keyboard.
  final bool enabled;

  /// Pre-checked in the create-room palette.
  final bool isDefault;

  @override
  List<Object?> get props => [emoji, category, group, enabled, isDefault];
}

/// The whole server-driven reaction catalogue: which emojis exist, where they
/// appear, and what each one does to the phone.
///
/// Replaces the hard-coded `kReactionEmojis` list and the three haptic patterns
/// that used to live in `watch_cubit.dart`. Fetched on launch, cached on disk,
/// and refreshed on room entry when the launch fetch failed.
class EmojiCatalog extends Equatable {
  EmojiCatalog({
    required this.revision,
    required this.patterns,
    required this.emojis,
  }) : _byEmoji = {for (final e in emojis) e.emoji: e};

  /// Content hash from the server; replayed on the next fetch so an unchanged
  /// catalogue answers with an empty body instead of ~90 rows.
  final String revision;

  /// Vibration types, keyed by slug.
  final Map<String, VibrationPattern> patterns;

  /// Every entry, already in the order the admin arranged.
  final List<CatalogEmoji> emojis;

  final Map<String, CatalogEmoji> _byEmoji;

  /// The emojis the picker shows, in palette order.
  late final List<String> palette = [
    for (final e in emojis)
      if (e.enabled) e.emoji,
  ];

  /// The emojis a new room starts with checked.
  late final List<String> defaults = [
    for (final e in emojis)
      if (e.enabled && e.isDefault) e.emoji,
  ];

  /// [palette], split into the admin's section headings while preserving order.
  late final Map<String, List<String>> sections = _buildSections();

  Map<String, List<String>> _buildSections() {
    final out = <String, List<String>>{};
    for (final e in emojis) {
      if (!e.enabled) continue;
      final key = (e.category ?? '').trim();
      out.putIfAbsent(key.isEmpty ? 'Other' : key, () => <String>[]).add(e.emoji);
    }
    return out;
  }

  bool get isEmpty => emojis.isEmpty;

  /// The vibration for [emoji], or null when it is silent, unknown, or points at
  /// a pattern this payload does not carry (a muted or deleted type).
  VibrationPattern? patternFor(String emoji) {
    final slug = _byEmoji[emoji]?.group;
    if (slug == null) return null;
    final pattern = patterns[slug];
    return (pattern == null || pattern.isEmpty) ? null : pattern;
  }

  @override
  List<Object?> get props => [revision, patterns, emojis];
}
