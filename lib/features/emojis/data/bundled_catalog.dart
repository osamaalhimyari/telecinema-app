import '/core/constants/reaction_emojis.dart';
import '../domain/entities/emoji_catalog.dart';

// ===========================================================================
// The catalogue compiled into the app.
//
// Used only when the server has never been reached and nothing is cached yet —
// a first launch on a plane, or a server that is down. It reproduces exactly
// what the app hard-coded before the catalogue moved server-side, so that
// worst case is "the app behaves like the previous release", not "no emojis".
//
// The server's seed migration mirrors this list, so the first successful fetch
// is normally a no-op swap.
// ===========================================================================

/// Laughing emojis → a celebratory triple buzz.
const _laughEmojis = {'😂', '🤣'};

/// Heart code points, matched **per rune** so every variation is caught —
/// `❤` vs `❤️` (with the U+FE0F selector), the colored hearts, and the
/// decorative ones — without listing each rendered string.
const _heartRunes = <int>{
  0x2764, 0x2763, 0x2665, // ❤ ❣ ♥
  0x1F90D, 0x1F9E1, 0x1F49B, 0x1F49A, 0x1F499, 0x1F49C, 0x1F90E, 0x1F5A4, // colored
  0x1F496, 0x1F497, 0x1F493, 0x1F49E, 0x1F495, 0x1F498, 0x1F49D, 0x1F49F, // decorative
  0x1F494, // 💔 broken
};

/// Heart-ish faces grouped with hearts (not hearts themselves).
const _heartFaces = {'😘', '🥰', '😍', '🍆'};

/// Scared / anguished faces → a trembling shiver.
const _scaredEmojis = {'😦', '😧', '😨', '😱', '😰', '😮', '😯'};

/// Pre-selected in the create-room palette on a fresh install.
const _bundledDefaults = {'👍', '👎', '😂', '❤️', '🔥', '😮', '😢', '😑'};

/// Two emojis `defaultReactions` pre-selected that were missing from the palette
/// grid — an old inconsistency. They belong in the palette, so they are added
/// here (and seeded the same way server-side).
const _missingFromGrid = <String, String?>{'😮': 'scared', '😑': null};

/// Scared faces that were only ever reachable from the phone's own emoji
/// keyboard. Hidden from the palette, but kept so they still shiver when picked.
const _keyboardOnly = <String, String?>{'😦': 'scared', '😧': 'scared', '😯': 'scared'};

/// Which of the three bundled vibrations an emoji belongs to, or null if silent.
String? _bundledGroupFor(String emoji) {
  if (_laughEmojis.contains(emoji)) return 'laugh';
  if (_heartFaces.contains(emoji)) return 'heart';
  for (final rune in emoji.runes) {
    if (_heartRunes.contains(rune)) return 'heart';
  }
  if (_scaredEmojis.contains(emoji)) return 'scared';
  return null;
}

/// Section heading for a [kReactionEmojis] index, matching the comment blocks
/// that file is grouped into.
String _bundledCategoryFor(int index) {
  if (index < 24) return 'Smileys';
  if (index < 48) return 'Reactions';
  if (index < 60) return 'Gestures';
  if (index < 72) return 'Hearts';
  return 'Fun';
}

VibrationPattern _pattern(String slug, String name, List<int> offsets) => VibrationPattern(
  slug: slug,
  name: name,
  pulses: [for (final at in offsets) VibrationPulse(at: at)],
);

/// Builds the offline catalogue. `revision` is empty so it is never replayed to
/// the server as a known revision — the first fetch always returns a full body.
EmojiCatalog buildBundledCatalog() {
  final emojis = <CatalogEmoji>[
    for (var i = 0; i < kReactionEmojis.length; i++)
      CatalogEmoji(
        emoji: kReactionEmojis[i],
        category: _bundledCategoryFor(i),
        group: _bundledGroupFor(kReactionEmojis[i]),
        isDefault: _bundledDefaults.contains(kReactionEmojis[i]),
      ),
    // Shown in the palette — they were pre-selected but had no grid entry.
    for (final entry in _missingFromGrid.entries)
      CatalogEmoji(
        emoji: entry.key,
        category: 'Reactions',
        group: entry.value,
        isDefault: _bundledDefaults.contains(entry.key),
      ),
    // Hidden from the palette, but they keep their vibration.
    for (final entry in _keyboardOnly.entries)
      CatalogEmoji(
        emoji: entry.key,
        category: 'Reactions',
        group: entry.value,
        enabled: false,
      ),
  ];

  return EmojiCatalog(
    revision: '',
    patterns: {
      'laugh': _pattern('laugh', 'Laugh', const [0, 110, 220]),
      'heart': _pattern('heart', 'Heartbeat', const [0, 150, 600, 750]),
      'scared': _pattern('scared', 'Shiver', const [0, 60, 120, 180, 240]),
    },
    emojis: emojis,
  );
}
