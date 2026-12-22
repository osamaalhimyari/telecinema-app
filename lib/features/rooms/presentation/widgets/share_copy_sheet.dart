import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/injections/injection.dart';
import '../bloc/share_copy/share_copy_cubit.dart';
import '../bloc/share_copy/share_copy_state.dart';

/// "Share a copy": creates a copy-room link (`<host>/r/<token>`) for the room
/// and shows it with a QR, copy and system share. Whoever opens it can copy the
/// room into one of their own groups.
class ShareCopySheet extends StatelessWidget {
  const ShareCopySheet({super.key, required this.roomName});

  final String? roomName;

  static Future<void> show(BuildContext context, {required String slug, String? roomName}) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => BlocProvider<ShareCopyCubit>(
        create: (_) => sl<ShareCopyCubit>(param1: slug)..load(),
        child: ShareCopySheet(roomName: roomName),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: BlocBuilder<ShareCopyCubit, ShareCopyState>(
          builder: (context, state) {
            final link = state.link;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  roomName ?? context.tr(TranslationKeys.shareCopy),
                  style: context.text.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  context.tr(TranslationKeys.shareCopyHint),
                  style: context.text.bodySmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                if (state.status == ShareCopyStatus.loading)
                  const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()))
                else if (state.status == ShareCopyStatus.failure || link == null) ...[
                  Icon(Icons.link_off_rounded, size: 40, color: context.colors.error),
                  const SizedBox(height: 8),
                  Text(
                    context.tr(state.errorKey ?? TranslationKeys.errorUnknown),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: context.read<ShareCopyCubit>().load,
                    child: Text(context.tr(TranslationKeys.retry)),
                  ),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: QrImageView(data: link.url, size: 200, backgroundColor: Colors.white),
                  ),
                  const SizedBox(height: 8),
                  SelectableText(link.url, textAlign: TextAlign.center, style: context.text.bodySmall),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      TextButton.icon(
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          final copied = context.tr(TranslationKeys.linkCopied);
                          await Clipboard.setData(ClipboardData(text: link.url));
                          if (context.mounted) Navigator.of(context).pop();
                          messenger
                            ..hideCurrentSnackBar()
                            ..showSnackBar(SnackBar(content: Text(copied)));
                        },
                        icon: const Icon(Icons.copy_rounded),
                        label: Text(context.tr(TranslationKeys.copyLink)),
                      ),
                      TextButton.icon(
                        onPressed: () => SharePlus.instance.share(
                          ShareParams(text: link.url, subject: roomName),
                        ),
                        icon: const Icon(Icons.ios_share_rounded),
                        label: Text(context.tr(TranslationKeys.share)),
                      ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
