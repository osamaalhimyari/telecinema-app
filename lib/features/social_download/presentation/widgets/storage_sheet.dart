import 'package:material_ui/material_ui.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../../data/social_dl_channel.dart';
import 'quality_sheet.dart';

const _gb = 1024 * 1024 * 1024;

/// The "keep at most" choices in bytes; 0 = no limit.
const storageLimits = [1 * _gb, 2 * _gb, 5 * _gb, 10 * _gb, 0];

/// The space the downloads take now, and the most they may take. Nothing is
/// ever deleted to make room: at the limit new downloads don't start.
Future<void> showStorageSheet(BuildContext context, SocialDlChannel channel) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(child: StorageSettings(channel: channel)),
  );
}

class StorageSettings extends StatefulWidget {
  const StorageSettings({super.key, required this.channel});

  final SocialDlChannel channel;

  @override
  State<StorageSettings> createState() => _StorageSettingsState();
}

class _StorageSettingsState extends State<StorageSettings> {
  int? _used;
  int _limit = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await widget.channel.storage();
    if (!mounted) return;
    setState(() {
      _used = s.used;
      _limit = s.limit;
    });
  }

  Future<void> _set(int bytes) async {
    setState(() => _limit = bytes);
    try {
      await widget.channel.setLimit(bytes);
    } catch (_) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final used = _used;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            context.tr(TranslationKeys.socialDlStorage),
            style: context.text.titleMedium,
          ),
        ),
        ListTile(
          dense: true,
          leading: const Icon(Icons.sd_storage_outlined),
          title: Text(context.tr(TranslationKeys.socialDlStorageUsed)),
          trailing: Text(
            used == null ? '…' : (used == 0 ? '0 MB' : formatBytes(used)),
            style: context.text.titleSmall,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            context.tr(TranslationKeys.socialDlKeepAtMost),
            style: context.text.labelLarge?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ),
        for (final bytes in storageLimits)
          ListTile(
            dense: true,
            title: Text(
              bytes == 0
                  ? context.tr(TranslationKeys.socialDlNoLimit)
                  : '${bytes ~/ _gb} GB',
            ),
            trailing: _limit == bytes
                ? Icon(Icons.check_rounded, color: context.colors.primary)
                : null,
            onTap: () => _set(bytes),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Text(
            context.tr(TranslationKeys.socialDlStorageNote),
            style: context.text.bodySmall?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
