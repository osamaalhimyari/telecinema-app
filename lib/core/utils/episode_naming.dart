/// How a series room and its videos are named: the room is the show alone
/// (`Breaking Bad`), a video is its number and its IMDb name (`S1E1 (Pilot)`).
library;

/// `S1E1`, or `E1` for a show without seasons.
String episodeLabel(int? season, int episode) =>
    season != null && season > 0 ? 'S${season}E$episode' : 'E$episode';

/// `S1E1 (Pilot)`; only `S1E1` when the episode has no [name].
String episodeTitle(int? season, int episode, [String? name]) {
  final label = episodeLabel(season, episode);
  final n = name?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
  // "Episode 3" / "Episode #1.3" is IMDb's placeholder for an unnamed episode.
  if (n.isEmpty || RegExp(r'^episode\s*#?\d+(\.\d+)?$', caseSensitive: false).hasMatch(n)) return label;
  return '$label ($n)';
}

/// The name a room is created with from an episode: `Breaking Bad — S1E1
/// (Pilot)`. The server keeps `Breaking Bad` as the room's name and the rest as
/// its first video's title. At most [max] characters (a server limit): a long
/// episode name is cut, the number never is.
String roomNameForEpisode(String show, String epTitle, {int max = 80}) {
  final s = show.trim();
  var full = '$s — $epTitle';
  if (full.length <= max) return full;
  final open = epTitle.indexOf(' (');
  if (open > 0 && epTitle.endsWith(')')) {
    final label = epTitle.substring(0, open);
    final name = epTitle.substring(open + 2, epTitle.length - 1);
    final room = max - s.length - 3 - label.length - 4; // " — " + " (" + "…)"
    if (room >= 6) return '$s — $label (${name.substring(0, room).trimRight()}…)';
    full = '$s — $label';
    if (full.length <= max) return full;
  }
  return full.substring(0, max);
}

/// An episode's name on IMDb (`Pilot`), or null: videos are named after it,
/// not after what a source calls its page.
typedef EpisodeNameLookup = Future<String?> Function(int? season, int episode);
