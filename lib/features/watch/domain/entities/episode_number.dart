/// An episode number read from a video's name (`S01E02`, `S1E2`, `S1-E2`,
/// `S1 E2`, or `E02` for a show without seasons), and the same name with
/// another number written in the same style.
class EpisodeNumber {
  const EpisodeNumber._(this.name, this.season, this.episode, this._match);

  /// The name the number was read from.
  final String name;

  /// Null for a name with only an episode (`E02`).
  final int? season;
  final int episode;
  final RegExpMatch _match;

  static final _withSeason = RegExp(
    r'(?<![A-Za-z0-9])([Ss])(\d{1,3})(\s*[-_. ]?\s*)([Ee])(\d{1,4})(?!\d)',
  );
  static final _episodeOnly = RegExp(r'(?<![A-Za-z0-9])([Ee])(\d{1,4})(?!\d)');

  /// The last number in [name], or null when it has none.
  static EpisodeNumber? parse(String name) {
    final full = _withSeason.allMatches(name).lastOrNull;
    if (full != null) {
      return EpisodeNumber._(name, int.parse(full.group(2)!), int.parse(full.group(5)!), full);
    }
    final short = _episodeOnly.allMatches(name).lastOrNull;
    if (short != null) return EpisodeNumber._(name, null, int.parse(short.group(2)!), short);
    return null;
  }

  /// The highest number among [names] (season first, then episode).
  static EpisodeNumber? latest(Iterable<String> names) {
    EpisodeNumber? best;
    for (final n in names) {
      final e = parse(n);
      if (e != null && (best == null || e.compareTo(best) > 0)) best = e;
    }
    return best;
  }

  int compareTo(EpisodeNumber other) {
    final s = (season ?? 0).compareTo(other.season ?? 0);
    return s != 0 ? s : episode.compareTo(other.episode);
  }

  /// `S01E02` / `E02`, as shown to the user.
  String get label => season == null ? 'E${_pad(episode, 2)}' : 'S${_pad(season!, 2)}E${_pad(episode, 2)}';

  /// [name] with only the number changed, keeping its letters, separator and
  /// zero padding: `Show S1-E4` → `Show S1-E5`.
  String withNumber({int? season, required int episode}) {
    final m = _match;
    final String tag;
    if (this.season == null) {
      tag = season == null
          ? '${m.group(1)}${_pad(episode, m.group(2)!.length)}'
          : 'S${_pad(season, 2)}${m.group(1)}${_pad(episode, m.group(2)!.length)}';
    } else {
      tag = '${m.group(1)}${_pad(season ?? this.season!, m.group(2)!.length)}${m.group(3)}'
          '${m.group(4)}${_pad(episode, m.group(5)!.length)}';
    }
    return name.replaceRange(m.start, m.end, tag);
  }

  /// The text before the number, without trailing separators: the show's name
  /// in names like `Show — S01E02`.
  String get showName => name.substring(0, _match.start).replaceAll(RegExp(r'[\s\-–—_|:.·]+$'), '').trim();

  static String _pad(int n, int width) => n.toString().padLeft(width, '0');
}
