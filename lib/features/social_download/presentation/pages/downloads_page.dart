import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:share_plus/share_plus.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/features/cache/data/device_exporter.dart';
import '/injections/injection.dart';
import '../../data/downloads_store.dart';
import '../../data/social_dl_channel.dart';
import '../bloc/social_downloads_cubit.dart';
import '../widgets/playlist_sheet.dart';
import '../widgets/quality_sheet.dart';
import '../widgets/storage_sheet.dart';
import 'local_player_page.dart';

/// Downloads from YouTube, Instagram, TikTok… : paste a link and pick a
/// quality (audio first, then video). The download runs in the background
/// with a notification, like one started from the Share menu of another app.
/// Everything is kept in one list; each row shows whether it is video or audio.
class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key, this.initialUrl});

  /// A link shared from another app: read at once.
  final String? initialUrl;

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  final _link = TextEditingController();
  final _channel = sl<SocialDlChannel>();
  bool _reading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    sl<SocialDownloadsCubit>().refresh();
    final url = widget.initialUrl?.trim();
    if (url != null && url.isNotEmpty) {
      _link.text = url;
      WidgetsBinding.instance.addPostFrameCallback((_) => _read());
    }
  }

  @override
  void didUpdateWidget(DownloadsPage old) {
    super.didUpdateWidget(old);
    final url = widget.initialUrl?.trim();
    if (url != null && url.isNotEmpty && url != old.initialUrl) {
      _link.text = url;
      _read();
    }
  }

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (!mounted || text.isEmpty) return;
    _link.text = linkIn(text) ?? text.trim();
    await _read();
  }

  Future<void> _read() async {
    if (_reading) return;
    final url = linkIn(_link.text) ?? '';
    if (url.isEmpty) {
      setState(() => _error = TranslationKeys.socialDlNoLink);
      return;
    }
    if (!_channel.supported) {
      setState(() => _error = TranslationKeys.socialDlAndroidOnly);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _reading = true;
      _error = null;
    });
    SocialInfo info;
    try {
      info = await _channel.info(url);
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() {
          _reading = false;
          _error = socialErrorKey(e.message);
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => _reading = false);
    final cubit = sl<SocialDownloadsCubit>();
    String? refused;
    if (info.isPlaylist) {
      // A playlist: tick its videos, then one quality for all of them.
      final picked = await showPlaylistSheet(context, info);
      if (picked == null || !mounted) return;
      refused = await cubit.startAll(info, picked.entries, picked.quality);
    } else {
      final picked = info.qualities.length == 1
          ? info.qualities.first
          : await showQualitySheet(context, info);
      if (picked == null || !mounted) return;
      refused = await cubit.start(info, picked);
    }
    if (!mounted) return;
    if (refused != null) {
      // The storage limit: nothing started, nothing was deleted.
      setState(() => _error = refused);
      return;
    }
    _link.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr(TranslationKeys.socialDownloads)),
        actions: [
          if (_channel.supported)
            IconButton(
              tooltip: context.tr(TranslationKeys.socialDlStorage),
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => showStorageSheet(context, _channel),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _link,
                    keyboardType: TextInputType.url,
                    textDirection: TextDirection.ltr,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _read(),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: context.tr(TranslationKeys.socialDlHint),
                      prefixIcon: const Icon(Icons.link_rounded),
                      suffixIcon: IconButton(
                        tooltip: context.tr(TranslationKeys.socialDlPaste),
                        icon: const Icon(Icons.content_paste_rounded),
                        onPressed: _reading ? null : _paste,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _reading ? null : _read,
                  child: _reading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(context.tr(TranslationKeys.socialDlGet)),
                ),
              ],
            ),
          ),
          // The first time on this phone the downloader itself is fetched.
          BlocSelector<
            SocialDownloadsCubit,
            SocialDownloadsState,
            SocialPrepare?
          >(
            bloc: sl<SocialDownloadsCubit>(),
            selector: (state) => state.prepare,
            builder: (context, prepare) {
              if (prepare == null && !_reading) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      prepare == null
                          ? context.tr(TranslationKeys.socialDlReading)
                          : '${context.tr(TranslationKeys.socialDlPreparing).replaceAll('{mb}', '${prepare.megabytes}')} ${prepare.percent}%',
                      style: context.text.bodySmall?.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                    if (prepare != null) ...[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: prepare.percent / 100,
                          minHeight: 4,
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                context.tr(_error!),
                style: context.text.bodySmall?.copyWith(
                  color: context.colors.error,
                ),
              ),
            ),
          Expanded(
            child: BlocBuilder<SocialDownloadsCubit, SocialDownloadsState>(
              bloc: sl<SocialDownloadsCubit>(),
              builder: (context, state) => _list(context, state.items),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(BuildContext context, List<SocialItem> items) {
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            context.tr(TranslationKeys.socialDlEmpty),
            textAlign: TextAlign.center,
            style: context.text.bodyMedium?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: items.length,
      separatorBuilder: (_, _) =>
          const Divider(height: 1, indent: 16, endIndent: 16),
      itemBuilder: (context, i) => _DownloadTile(item: items[i]),
    );
  }
}

class _DownloadTile extends StatelessWidget {
  const _DownloadTile({required this.item});

  final SocialItem item;

  String _meta(BuildContext context) {
    final label = item.kind == item.quality.kind
        ? qualityLabel(context, item.quality)
        : '';
    return [
      if (item.site.isNotEmpty) item.site,
      label,
      formatBytes(item.size),
    ].where((s) => s.isNotEmpty).join(' · ');
  }

  Future<void> _save(BuildContext context) async {
    final path = item.path;
    if (path == null) return;
    final saved = await DeviceExporter().saveFile(path, _fileName());
    if (!context.mounted) return;
    if (saved == null) {
      context.showSnack(context.tr(TranslationKeys.saveToDeviceFailed));
    } else if (saved.isNotEmpty) {
      context.showSnack('${context.tr(TranslationKeys.savedToDevice)}: $saved');
    }
  }

  /// The title as a file name, with the file's own extension.
  String _fileName() {
    final path = item.path ?? '';
    final ext = path.contains('.') ? path.substring(path.lastIndexOf('.')) : '';
    final base = item.title
        .replaceAll(RegExp(r'[\\/:*?"<>|\n\r]+'), ' ')
        .trim();
    final short = base.length > 80 ? base.substring(0, 80).trim() : base;
    return '${short.isEmpty ? 'TeleCinema' : short}$ext';
  }

  @override
  Widget build(BuildContext context) {
    final cubit = sl<SocialDownloadsCubit>();
    final downloading = item.status == SocialStatus.downloading;
    final failed = item.status == SocialStatus.failed;
    return ListTile(
      onTap: item.status == SocialStatus.done && item.path != null
          ? () => LocalPlayerPage.open(
              context,
              path: item.path!,
              title: item.title,
            )
          : null,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: 72,
          height: 44,
          child: item.thumbnail == null
              ? ColoredBox(
                  color: context.colors.surfaceContainerHighest,
                  child: Icon(
                    item.kind == SocialKind.audio
                        ? Icons.music_note_rounded
                        : Icons.movie_outlined,
                  ),
                )
              : CachedNetworkImage(
                  imageUrl: item.thumbnail!,
                  fit: BoxFit.cover,
                  errorWidget: (_, _, _) =>
                      ColoredBox(color: context.colors.surfaceContainerHighest),
                ),
        ),
      ),
      title: Text(
        item.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: context.text.bodyMedium,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 2),
          if (failed)
            Text(
              context.tr(item.errorKey ?? TranslationKeys.socialDlFailed),
              style: context.text.bodySmall?.copyWith(
                color: context.colors.error,
              ),
            )
          else
            Text(
              !downloading
                  ? _meta(context)
                  : item.waiting
                  ? context.tr(TranslationKeys.socialDlWaiting)
                  : '${_meta(context)} · ${item.progress.floor()}%',
              style: context.text.bodySmall,
            ),
          if (downloading && !item.waiting) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: item.progress <= 0 ? null : item.progress / 100,
                minHeight: 4,
              ),
            ),
          ],
        ],
      ),
      trailing: downloading
          ? IconButton(
              tooltip: context.tr(TranslationKeys.cancel),
              icon: const Icon(Icons.close_rounded),
              onPressed: () => cubit.cancel(item),
            )
          : failed
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: context.tr(TranslationKeys.socialDlAgain),
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: () async {
                    final refused = await cubit.retry(item);
                    if (refused != null && context.mounted) {
                      context.showSnack(context.tr(refused));
                    }
                  },
                ),
                IconButton(
                  tooltip: context.tr(TranslationKeys.delete),
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => cubit.delete(item),
                ),
              ],
            )
          : PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'share':
                    await SharePlus.instance.share(
                      ShareParams(files: [XFile(item.path!)], text: item.title),
                    );
                  case 'save':
                    await _save(context);
                  case 'delete':
                    await cubit.delete(item);
                }
              },
              itemBuilder: (ctx) => [
                PopupMenuItem(
                  value: 'share',
                  child: ListTile(
                    leading: const Icon(Icons.share_rounded),
                    title: Text(ctx.tr(TranslationKeys.share)),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'save',
                  child: ListTile(
                    leading: const Icon(Icons.save_alt_rounded),
                    title: Text(ctx.tr(TranslationKeys.saveToDevice)),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    leading: const Icon(Icons.delete_outline_rounded),
                    title: Text(ctx.tr(TranslationKeys.delete)),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
    );
  }
}
