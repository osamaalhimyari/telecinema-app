import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../../data/social_dl_channel.dart';

String formatBytes(int? bytes) {
  if (bytes == null || bytes <= 0) return '';
  const units = ['B', 'KB', 'MB', 'GB'];
  var v = bytes.toDouble();
  var u = 0;
  while (v >= 1024 && u < units.length - 1) {
    v /= 1024;
    u++;
  }
  return '${v.toStringAsFixed(v >= 100 || u == 0 ? 0 : 1)} ${units[u]}';
}

/// "720p", "Best", "MP3", "M4A · 129 kbps".
String qualityLabel(BuildContext context, SocialQuality q) {
  if (q.kind == SocialKind.audio) {
    if (q.mp3) return 'MP3';
    // A playlist's "best audio for all", before a video settled it.
    if (q.auto && !q.exact) return context.tr(TranslationKeys.socialDlBest);
    final ext = q.ext.isEmpty ? 'M4A' : q.ext.toUpperCase();
    return q.abr > 0 ? '$ext · ${q.abr} kbps' : ext;
  }
  if (q.height <= 0) return context.tr(TranslationKeys.socialDlBest);
  return q.auto && !q.exact
      ? '${context.tr(TranslationKeys.socialDlUpTo)} ${q.height}p'
      : '${q.height}p';
}

/// One row per quality with its size, audio first, each kind under its
/// header. [onTap] gets the tapped one.
List<Widget> qualityRows(
  BuildContext ctx,
  List<SocialQuality> qualities,
  void Function(SocialQuality) onTap,
) => [
  for (final (kind, header) in [
    (SocialKind.audio, TranslationKeys.socialDlAudio),
    (SocialKind.video, TranslationKeys.socialDlVideo),
  ])
    if (qualities.any((q) => q.kind == kind)) ...[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(
          ctx.tr(header),
          style: ctx.text.labelLarge?.copyWith(
            color: ctx.colors.onSurfaceVariant,
          ),
        ),
      ),
      for (final q in qualities.where((q) => q.kind == kind))
        ListTile(
          leading: Icon(
            kind == SocialKind.audio
                ? Icons.music_note_rounded
                : Icons.movie_rounded,
          ),
          title: Text(qualityLabel(ctx, q)),
          trailing: Text(formatBytes(q.bytes), style: ctx.text.bodySmall),
          onTap: () => onTap(q),
        ),
    ],
];

/// The link's picture and title, then one row per quality with its size.
/// Returns the picked quality, or null when closed.
Future<SocialQuality?> showQualitySheet(BuildContext context, SocialInfo info) {
  return showModalBottomSheet<SocialQuality>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 96,
                      height: 54,
                      child: info.thumbnail == null
                          ? ColoredBox(
                              color: ctx.colors.surfaceContainerHighest,
                              child: const Icon(Icons.movie_outlined),
                            )
                          : CachedNetworkImage(
                              imageUrl: info.thumbnail!,
                              fit: BoxFit.cover,
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          info.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: ctx.text.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            info.site,
                            if (info.uploader != null) info.uploader!,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ctx.text.bodySmall?.copyWith(
                            color: ctx.colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                ctx.tr(TranslationKeys.chooseQuality),
                style: ctx.text.titleSmall,
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: qualityRows(
                  ctx,
                  info.qualities,
                  (q) => Navigator.of(ctx).pop(q),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}
