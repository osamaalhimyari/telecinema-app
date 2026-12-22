import 'package:material_ui/material_ui.dart';

/// One link source from Admin → Sources (`GET /api/sources`). The app draws a
/// button per source and picks the flow from these flags, so nothing here
/// names a source.
class LinkSource {
  const LinkSource({
    required this.key,
    required this.label,
    required this.icon,
    required this.kind,
    required this.askName,
    required this.acceptsLink,
    required this.preload,
    required this.hasEpisodes,
    required this.sites,
  });

  final String key;

  /// Name in the user's language.
  final String label;
  final String icon;

  /// `direct` (mp4 / hls links) or `magnet` (torrents).
  final String kind;
  final bool askName;
  final bool acceptsLink;
  final bool preload;
  final bool hasEpisodes;

  /// Mirror urls, sent only when the admin listed more than one.
  final List<({String url, String? label})> sites;

  bool get isMagnet => kind == 'magnet';

  factory LinkSource.fromJson(Map<String, dynamic> j) {
    final rawSites = j['sites'];
    return LinkSource(
      key: (j['key'] ?? '').toString(),
      label: (j['label'] ?? j['key'] ?? '').toString(),
      icon: (j['icon'] ?? 'link').toString(),
      kind: (j['kind'] ?? 'direct').toString(),
      askName: j['askName'] != false,
      acceptsLink: j['acceptsLink'] == true,
      preload: j['preload'] == true,
      hasEpisodes: j['hasEpisodes'] == true,
      sites: rawSites is List
          ? rawSites
              .whereType<Map>()
              .map((m) => (url: (m['url'] ?? '').toString(), label: m['label']?.toString()))
              .where((s) => s.url.isNotEmpty)
              .toList()
          : const [],
    );
  }

  /// The admin's icon name → a Material icon.
  IconData get iconData => switch (icon) {
    'download' => Icons.download_rounded,
    'play' => Icons.play_circle_outline_rounded,
    'film' => Icons.movie_outlined,
    'magnet' => Icons.bolt_rounded,
    'tv' => Icons.tv_rounded,
    'globe' => Icons.public_rounded,
    'cloud' => Icons.cloud_outlined,
    'folder' => Icons.folder_outlined,
    'database' => Icons.storage_rounded,
    'star' => Icons.star_outline_rounded,
    _ => Icons.link_rounded,
  };
}
