import 'package:equatable/equatable.dart';

import 'social_dl_channel.dart';

enum SocialStatus { downloading, done, failed }

/// One row of the Downloads page: a waiting, running, failed or finished
/// download. [job] is what Android was given (sent again to download again).
class SocialItem extends Equatable {
  const SocialItem({
    required this.job,
    this.kindOverride,
    this.path,
    this.size,
    this.status = SocialStatus.downloading,
    this.progress = 0,
    this.errorKey,
    this.waiting = false,
  });

  final Map<String, dynamic> job;
  final SocialKind? kindOverride;
  final String? path;
  final int? size;
  final SocialStatus status;

  /// 0–100 while downloading.
  final double progress;
  final String? errorKey;

  /// Queued behind the two that download now.
  final bool waiting;

  String get id => job['id']?.toString() ?? '';
  String get url => job['url']?.toString() ?? '';
  String get title => job['title']?.toString() ?? '';
  String get site => job['site']?.toString() ?? '';
  String? get thumbnail {
    final t = job['thumbnail']?.toString();
    return t == null || t.isEmpty ? null : t;
  }

  SocialQuality get quality => SocialQuality(
    Map<String, dynamic>.from(job['quality'] as Map? ?? const {}),
  );

  /// What the file turned out to be (a "best" download can be audio).
  SocialKind get kind => kindOverride ?? quality.kind;

  /// A running download (`active()` or a `started` event).
  factory SocialItem.running(Map<String, dynamic> job) => SocialItem(
    job: job,
    progress: (job['progress'] as num?)?.toDouble() ?? 0,
    waiting: job['waiting'] == true,
  );

  /// A row of `list()`: finished, or failed (also one cut off by the app
  /// closing, or whose file was deleted) and ready to download again.
  factory SocialItem.stored(Map<String, dynamic> item) =>
      item['status'] == 'failed'
      ? SocialItem(
          job: item,
          status: SocialStatus.failed,
          errorKey: socialErrorKey(item['error']?.toString()),
        )
      : SocialItem.done(item);

  /// A finished download (`list()` or a `done` event).
  factory SocialItem.done(Map<String, dynamic> item) => SocialItem(
    job: item,
    kindOverride: switch (item['kind']) {
      'audio' => SocialKind.audio,
      'video' => SocialKind.video,
      _ => null,
    },
    path: item['path']?.toString(),
    size: (item['size'] as num?)?.toInt(),
    status: SocialStatus.done,
    progress: 100,
  );

  SocialItem copyWith({
    SocialStatus? status,
    double? progress,
    String? errorKey,
    bool? waiting,
  }) => SocialItem(
    job: job,
    kindOverride: kindOverride,
    path: path,
    size: size,
    status: status ?? this.status,
    progress: progress ?? this.progress,
    errorKey: errorKey ?? this.errorKey,
    waiting: waiting ?? this.waiting,
  );

  @override
  List<Object?> get props => [
    id,
    kindOverride,
    path,
    size,
    status,
    progress,
    errorKey,
    waiting,
  ];
}
