import '/core/utils/size_label.dart';
import 'dart:convert';

/// One result of a source step (find / episodes / resolve). A result with a
/// [url] is playable; one with only a [ref] needs another resolve.
class SourceResult {
  const SourceResult({
    required this.label,
    required this.kind,
    this.quality,
    this.size,
    this.url,
    this.ref,
    this.via,
    this.seeders,
  });

  final String label;

  /// `mp4`, `hls` or `magnet`.
  final String kind;
  final String? quality;
  final int? size;
  final String? url;
  final Object? ref;

  /// Download rate (a torrent's seeders), when the source reports one.
  final int? seeders;

  /// How it was found: `{key, op, input}` — lets a Stream room ask the server
  /// to run the same step again for a fresh link.
  final ({String key, String op, Object? input})? via;

  bool get isMagnet => kind == 'magnet';
  bool get isPlayable => url != null && url!.isNotEmpty;

  factory SourceResult.fromJson(Map<String, dynamic> j, ({String key, String op, Object? input})? via) {
    final size = j['size'];
    final extra = j['extra'];
    final seeders = extra is Map ? extra['seeders'] : null;
    return SourceResult(
      label: (j['label'] ?? '').toString(),
      kind: (j['kind'] ?? 'mp4').toString(),
      quality: j['quality']?.toString(),
      size: size is num ? size.toInt() : null,
      url: j['url']?.toString(),
      ref: j['ref'],
      via: via,
      seeders: seeders is num ? seeders.toInt() : null,
    );
  }

  /// The ref a Stream room stores (≤ 4 KB), or null.
  ({String source, String ref})? get streamRef {
    final v = via;
    if (v == null) return null;
    final s = jsonEncode({'op': v.op, 'input': v.input, 'label': label, 'quality': quality});
    return s.length <= 4096 ? (source: v.key, ref: s) : null;
  }

  /// The tile's title: only the quality (`1080p FHD`). A torrent keeps its
  /// release name — that is what tells two of them apart.
  String get title => isMagnet ? label : qualityText(label, quality);

  /// The tile's second line: the size (`3.4 GB`), or `HLS` for a stream
  /// playlist (it has no size).
  String get meta {
    final s = sizeText(size);
    return s.isNotEmpty ? s : (kind == 'hls' ? 'HLS' : '');
  }
}

/// `episodes` answer: seasons / episodes, or [results] when the input already
/// pointed at one episode.
class SourceEpisodes {
  const SourceEpisodes({
    required this.seasons,
    required this.episodes,
    this.season,
    this.name,
    this.results,
  });

  final List<SourceSeason> seasons;
  final List<SourceEpisode> episodes;
  final int? season;
  final String? name;
  final List<SourceResult>? results;
}

class SourceSeason {
  const SourceSeason({required this.number, required this.title, this.ref, this.episodes});
  final int number;
  final String title;
  final Object? ref;
  final List<SourceEpisode>? episodes;
}

class SourceEpisode {
  const SourceEpisode({required this.number, required this.title, this.ref});
  final int number;
  final String title;
  final Object? ref;

  factory SourceEpisode.fromJson(Map<String, dynamic> j) => SourceEpisode(
    number: (j['number'] as num?)?.toInt() ?? 0,
    title: (j['title'] ?? '').toString(),
    ref: j['ref'],
  );
}
