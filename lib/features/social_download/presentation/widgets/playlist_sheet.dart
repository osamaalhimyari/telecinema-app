import 'package:material_ui/material_ui.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../../data/social_dl_channel.dart';
import 'quality_sheet.dart';

/// A playlist link: its videos to tick (all ticked at first), then one
/// quality for all of them — each video takes its best at or below it.
/// Returns the ticked videos and that quality, or null when closed.
Future<({List<SocialEntry> entries, SocialQuality quality})?> showPlaylistSheet(
  BuildContext context,
  SocialInfo info,
) {
  return showModalBottomSheet<
    ({List<SocialEntry> entries, SocialQuality quality})
  >(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
        ),
        child: PlaylistPicker(info: info),
      ),
    ),
  );
}

class PlaylistPicker extends StatefulWidget {
  const PlaylistPicker({super.key, required this.info});

  final SocialInfo info;

  @override
  State<PlaylistPicker> createState() => _PlaylistPickerState();
}

class _PlaylistPickerState extends State<PlaylistPicker> {
  late final List<bool> _picked = List.filled(
    widget.info.entries.length,
    true,
  );

  /// The second step: the quality for the ticked videos.
  bool _quality = false;

  int get _count => _picked.where((p) => p).length;

  List<SocialEntry> get _entries => [
    for (final (i, e) in widget.info.entries.indexed)
      if (_picked[i]) e,
  ];

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final count = _quality ? _count : info.entries.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: _quality
              ? IconButton(
                  icon: const BackButtonIcon(),
                  onPressed: () => setState(() => _quality = false),
                )
              : const Icon(Icons.playlist_play_rounded),
          title: Text(
            info.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.text.titleSmall,
          ),
          subtitle: Text(
            [
              '${context.tr(TranslationKeys.socialDlVideos)}: $count',
              if (info.site.isNotEmpty) info.site,
              if (info.uploader != null) info.uploader!,
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (_quality) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: Text(
              context.tr(TranslationKeys.socialDlQualityAll),
              style: context.text.bodySmall?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: qualityRows(
                context,
                info.qualities,
                (q) => Navigator.of(context).pop((entries: _entries, quality: q)),
              ),
            ),
          ),
        ] else ...[
          CheckboxListTile(
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: _count == _picked.length,
            title: Text(
              context.tr(TranslationKeys.socialDlSelectAll),
              style: context.text.titleSmall,
            ),
            onChanged: (v) => setState(
              () => _picked.fillRange(0, _picked.length, v ?? false),
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: info.entries.length,
              itemBuilder: (context, i) {
                final e = info.entries[i];
                return CheckboxListTile(
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _picked[i],
                  title: Text(
                    e.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  secondary: e.duration.isEmpty
                      ? null
                      : Text(e.duration, style: context.text.bodySmall),
                  onChanged: (v) => setState(() => _picked[i] = v ?? false),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: FilledButton(
              onPressed: _count == 0
                  ? null
                  : () => setState(() => _quality = true),
              child: Text(
                '${context.tr(TranslationKeys.socialDlDownloadPicked)} ($_count)',
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}
