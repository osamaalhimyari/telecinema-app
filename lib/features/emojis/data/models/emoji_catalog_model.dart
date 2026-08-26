import '../../domain/entities/emoji_catalog.dart';

/// JSON codec for [EmojiCatalog].
///
/// The same shape travels both ways: it is what `GET /api/emojis` returns and
/// what gets written to disk, so a cached catalogue is re-read by exactly the
/// code that parsed it over the wire.
class EmojiCatalogModel {
  const EmojiCatalogModel._();

  /// Reads the `data` object of the API envelope (or a cached copy of it).
  ///
  /// Deliberately forgiving: a row missing its emoji is skipped, an unknown
  /// strength falls back to a plain buzz, and a malformed `pulses` entry is
  /// dropped. A partly-bad payload should cost a few emojis, not the catalogue.
  static EmojiCatalog fromJson(Map<String, dynamic> json) {
    final patterns = <String, VibrationPattern>{};
    for (final raw in (json['groups'] as List<dynamic>? ?? const [])) {
      if (raw is! Map) continue;
      final slug = (raw['slug'] as String?)?.trim();
      if (slug == null || slug.isEmpty) continue;

      final pulses = <VibrationPulse>[];
      for (final p in (raw['pulses'] as List<dynamic>? ?? const [])) {
        if (p is! Map) continue;
        final at = (p['at'] as num?)?.toInt();
        if (at == null || at < 0) continue;
        pulses.add(
          VibrationPulse(at: at, strength: hapticStrengthFrom(p['intensity'] as String?)),
        );
      }
      pulses.sort((a, b) => a.at.compareTo(b.at));

      patterns[slug] = VibrationPattern(
        slug: slug,
        name: (raw['name'] as String?) ?? slug,
        pulses: pulses,
      );
    }

    final emojis = <CatalogEmoji>[];
    for (final raw in (json['emojis'] as List<dynamic>? ?? const [])) {
      if (raw is! Map) continue;
      final char = (raw['emoji'] as String?)?.trim();
      if (char == null || char.isEmpty) continue;
      emojis.add(
        CatalogEmoji(
          emoji: char,
          category: (raw['category'] as String?)?.trim().isEmpty ?? true
              ? null
              : (raw['category'] as String).trim(),
          group: (raw['group'] as String?)?.trim().isEmpty ?? true
              ? null
              : (raw['group'] as String).trim(),
          // Absent flags read as "shown, not default" — the friendlier default
          // for a server that predates one of these fields.
          enabled: raw['enabled'] as bool? ?? true,
          isDefault: raw['isDefault'] as bool? ?? false,
        ),
      );
    }

    return EmojiCatalog(
      revision: (json['revision'] as String?) ?? '',
      patterns: patterns,
      emojis: emojis,
    );
  }

  /// Serializes back to the wire/cache shape.
  static Map<String, dynamic> toJson(EmojiCatalog catalog) => {
    'revision': catalog.revision,
    'groups': [
      for (final p in catalog.patterns.values)
        {
          'slug': p.slug,
          'name': p.name,
          'pulses': [
            for (final pulse in p.pulses) {'at': pulse.at, 'intensity': pulse.strength.name},
          ],
        },
    ],
    'emojis': [
      for (final e in catalog.emojis)
        {
          'emoji': e.emoji,
          'category': e.category,
          'group': e.group,
          'enabled': e.enabled,
          'isDefault': e.isDefault,
        },
    ],
  };
}
