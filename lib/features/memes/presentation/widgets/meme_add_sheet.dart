import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/injections/injection.dart';
import '/logic/identity/identity_cubit.dart';
import '../bloc/meme_library_cubit.dart';
import '../bloc/meme_library_state.dart';
import '../bloc/meme_recorder_cubit.dart';
import '../bloc/meme_recorder_state.dart';

/// "Add a sound" — hold the button to record, or pick an audio file, name it,
/// and upload. The clip lands in the shared library, so it appears on every
/// other client's board straight away.
class MemeAddSheet extends StatelessWidget {
  const MemeAddSheet._();

  static Future<void> show(BuildContext context) {
    // The library cubit lives at the app root, but this sheet is often opened
    // from *inside* another route's sheet/panel — pass it down explicitly so it
    // resolves no matter which navigator ends up hosting this one.
    final library = context.read<MemeLibraryCubit>();

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      // Present above the soundboard sheet/panel that opened this, rather than
      // inside it — otherwise it inherits that sheet's cramped bottom area.
      useRootNavigator: true,
      builder: (_) => MultiBlocProvider(
        providers: [
          BlocProvider<MemeLibraryCubit>.value(value: library),
          BlocProvider<MemeRecorderCubit>(create: (_) => MemeRecorderCubit()),
        ],
        child: const MemeAddSheet._(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => const _AddView();
}

class _AddView extends StatefulWidget {
  const _AddView();

  @override
  State<_AddView> createState() => _AddViewState();
}

class _AddViewState extends State<_AddView> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickFile(BuildContext context) async {
    final file = await FilePicker.pickFile(type: FileType.audio);
    final path = file?.path;
    if (path == null || !context.mounted) return;
    await context.read<MemeRecorderCubit>().useFile(path);
    if (!context.mounted) return;
    // Seed the name from the file so the user usually just taps Add.
    if (_name.text.trim().isEmpty && file!.name.isNotEmpty) {
      _name.text = file.name.split('.').first;
    }
  }

  Future<void> _upload(BuildContext context) async {
    final recorder = context.read<MemeRecorderCubit>();
    final library = context.read<MemeLibraryCubit>();
    final clip = recorder.state;
    if (clip.clipPath == null) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final okMsg = context.tr(TranslationKeys.memeUploaded);
    final failMsg = context.tr(TranslationKeys.memeUploadFailed);

    final ok = await library.upload(
      filePath: clip.clipPath!,
      name: _name.text.trim().isEmpty ? 'Meme' : _name.text.trim(),
      durationMs: clip.clipDurationMs,
      // IdentityCubit's state *is* the display name.
      uploaderName: sl<IdentityCubit>().state,
    );

    messenger.showSnackBar(SnackBar(content: Text(ok ? okMsg : failMsg)));
    if (ok) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    // `useSafeArea` pads the top/left/right but deliberately leaves the bottom
    // flush to the screen edge, so the gesture bar / nav buttons would sit on
    // top of the record and Add controls. Lift the content clear of both the
    // keyboard (viewInsets) and the system bar (viewPadding).
    final media = MediaQuery.of(context);

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 4,
        bottom: media.viewInsets.bottom + media.viewPadding.bottom + 28,
      ),
      // Scrollable so the record circle and the Add row stay reachable on a
      // short viewport — landscape fullscreen leaves very little height.
      child: SingleChildScrollView(
        child: BlocBuilder<MemeRecorderCubit, MemeRecorderState>(
          builder: (context, state) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.tr(TranslationKeys.addMeme),
                style: context.text.titleLarge,
              ),
              const SizedBox(height: 20),

              _RecordButton(state: state),
              const SizedBox(height: 12),

              if (state.errorKey != null) ...[
                Text(
                  context.tr(state.errorKey!),
                  textAlign: TextAlign.center,
                  style: context.text.bodySmall?.copyWith(
                    color: context.colors.error,
                  ),
                ),
                const SizedBox(height: 12),
              ],

              if (!state.hasClip)
                TextButton.icon(
                  onPressed: state.isRecording
                      ? null
                      : () => _pickFile(context),
                  icon: const Icon(Icons.folder_open_rounded),
                  label: Text(context.tr(TranslationKeys.memePickFile)),
                ),

              if (state.hasClip) ...[
                TextField(
                  controller: _name,
                  maxLength: 40,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: context.tr(TranslationKeys.memeName),
                    hintText: context.tr(TranslationKeys.memeNameHint),
                    prefixIcon: const Icon(Icons.label_outline_rounded),
                  ),
                ),
                Row(
                  children: [
                    TextButton(
                      onPressed: () =>
                          context.read<MemeRecorderCubit>().discard(),
                      child: Text(context.tr(TranslationKeys.cancel)),
                    ),
                    const Spacer(),
                    BlocSelector<MemeLibraryCubit, MemeLibraryState, bool>(
                      selector: (s) => s.isUploading,
                      builder: (context, uploading) => FilledButton.icon(
                        onPressed: uploading ? null : () => _upload(context),
                        icon: uploading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.cloud_upload_outlined),
                        label: Text(context.tr(TranslationKeys.addMeme)),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Hold-to-record circle with a progress ring that fills toward the cap.
class _RecordButton extends StatelessWidget {
  const _RecordButton({required this.state});

  final MemeRecorderState state;

  @override
  Widget build(BuildContext context) {
    final recording = state.isRecording;
    final progress = (state.elapsedMs / MemeRecorderCubit.maxMs).clamp(
      0.0,
      1.0,
    );

    return Column(
      children: [
        GestureDetector(
          onTapDown: (_) => context.read<MemeRecorderCubit>().startRecording(),
          onTapUp: (_) => context.read<MemeRecorderCubit>().stopRecording(),
          onTapCancel: () => context.read<MemeRecorderCubit>().stopRecording(),
          child: SizedBox(
            width: 96,
            height: 96,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 96,
                  height: 96,
                  child: CircularProgressIndicator(
                    value: recording ? progress : (state.hasClip ? 1 : 0),
                    strokeWidth: 4,
                    backgroundColor: context.colors.surfaceContainerHighest,
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: recording ? 74 : 66,
                  height: recording ? 74 : 66,
                  decoration: BoxDecoration(
                    color: recording
                        ? context.colors.error
                        : state.hasClip
                        ? context.colors.primary
                        : context.colors.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    state.hasClip ? Icons.check_rounded : Icons.mic_rounded,
                    size: 30,
                    color: recording || state.hasClip
                        ? context.colors.onPrimary
                        : context.colors.onPrimaryContainer,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          state.hasClip
              ? '${(state.clipDurationMs / 1000).toStringAsFixed(1)}s'
              : recording
              ? '${(state.elapsedMs / 1000).toStringAsFixed(1)}s'
              : context.tr(TranslationKeys.memeRecordHint),
          style: context.text.bodyMedium?.copyWith(
            color: context.colors.outline,
          ),
        ),
      ],
    );
  }
}
