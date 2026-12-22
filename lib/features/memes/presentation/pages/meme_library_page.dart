import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/injections/injection.dart';
import '../../domain/entities/sound_meme.dart';
import '../../domain/services/meme_player.dart';
import '../bloc/meme_library_cubit.dart';
import '../bloc/meme_library_state.dart';
import '../widgets/meme_add_sheet.dart';

/// The soundboard as seen from Settings: every clip in the shared library, what
/// is downloaded, and the control to free that space.
///
/// Playing here is **local only** — auditioning a clip must not blast it at a
/// room you may be sitting in. Firing it for everyone is the in-room board's job.
class MemeLibraryPage extends StatelessWidget {
  const MemeLibraryPage({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BlocProvider<MemeLibraryCubit>.value(
          value: sl<MemeLibraryCubit>()..ensureFresh(),
          child: const MemeLibraryPage(),
        ),
      ),
    );
  }

  Future<void> _clear(BuildContext context) async {
    final cubit = context.read<MemeLibraryCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final done = context.tr(TranslationKeys.memeCacheCleared);

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.tr(TranslationKeys.memeClearCache)),
        content: Text(
          // Say plainly that nothing is lost — the clips come straight back.
          dialogContext.tr(TranslationKeys.memeCacheClearBody),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.tr(TranslationKeys.cancel)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(dialogContext.tr(TranslationKeys.memeClearCache)),
          ),
        ],
      ),
    );
    if (ok != true) return;

    await cubit.clearCache();
    messenger.showSnackBar(SnackBar(content: Text(done)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr(TranslationKeys.soundboard)),
        actions: [
          IconButton(
            tooltip: context.tr(TranslationKeys.addMeme),
            onPressed: () => MemeAddSheet.show(context),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: BlocBuilder<MemeLibraryCubit, MemeLibraryState>(
        builder: (context, state) {
          if (state.memes.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  context.tr(TranslationKeys.noMemes),
                  textAlign: TextAlign.center,
                  style: context.text.bodyMedium?.copyWith(
                    color: context.colors.outline,
                  ),
                ),
              ),
            );
          }

          return Column(
            children: [
              _cacheBar(context, state),
              const Divider(height: 1),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () => context.read<MemeLibraryCubit>().refresh(force: true),
                  child: ListView.separated(
                    itemCount: state.memes.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) => _tile(context, state, state.memes[i]),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _cacheBar(BuildContext context, MemeLibraryState state) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
    child: Row(
      children: [
        Icon(Icons.sd_storage_outlined, size: 20, color: context.colors.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr(TranslationKeys.memeCache),
                style: context.text.bodyLarge,
              ),
              FutureBuilder<int>(
                future: context.read<MemeLibraryCubit>().cachedBytes(),
                builder: (context, snap) {
                  final kb = ((snap.data ?? 0) / 1024).ceil();
                  return Text(
                    '${state.cachedIds.length}/${state.memes.length} · $kb KB',
                    style: context.text.bodySmall?.copyWith(
                      color: context.colors.outline,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: state.cachedIds.isEmpty ? null : () => _clear(context),
          child: Text(context.tr(TranslationKeys.memeClearCache)),
        ),
      ],
    ),
  );

  Widget _tile(BuildContext context, MemeLibraryState state, SoundMeme meme) {
    final downloading = state.downloading.contains(meme.id);
    final cached = state.cachedIds.contains(meme.id);

    return ListTile(
      leading: downloading
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(
              cached ? Icons.volume_up_rounded : Icons.cloud_download_outlined,
              color: cached ? context.colors.primary : context.colors.outline,
            ),
      title: Text(meme.name),
      subtitle: Text(
        '${meme.durationLabel} · ${(meme.fileSize / 1024).ceil()} KB',
        style: context.text.bodySmall,
      ),
      trailing: const Icon(Icons.play_arrow_rounded),
      // Local preview only — never broadcast from Settings.
      onTap: () async {
        final path = await context.read<MemeLibraryCubit>().ensureLocal(meme);
        if (path != null) await sl<MemePlayer>().play(meme.id, path);
      },
    );
  }
}
