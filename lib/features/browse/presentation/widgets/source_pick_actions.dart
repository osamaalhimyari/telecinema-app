import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '/features/sources/presentation/widgets/source_picker.dart';
import '/routes/routes_names.dart';

/// What happens with a link picked from a server-side source (Admin →
/// Sources), shared by the title page and an episode's page.
///
/// [pickMode] (the page was opened from a room, to add a video): returns
/// `{url, title}` for the room, or null when the link can't be added (a snack
/// says why). Otherwise asks Stream or Download, opens the Create Room screen
/// pre-filled, and returns null.
Future<Map<String, String>?> useSourcePick(
  BuildContext context,
  SourcePick pick, {
  required bool pickMode,
  required bool isSeries,
  String? imdbId,
  String? poster,
}) async {
  final r = pick.result;
  if (pickMode) {
    // A video added to a room is downloaded from a plain file link.
    if (r.isMagnet || r.kind == 'hls' || !r.isPlayable) {
      context.showSnack(context.tr(TranslationKeys.roomEpisodeNeedsSource));
      return null;
    }
    // Inside a room the video is titled by its episode alone (`S1E2 (Name)`).
    return {'url': r.url!, 'title': pick.episodeTitle ?? pick.roomName};
  }
  final how = await askStreamOrDownload(context, r);
  if (how == null || !context.mounted) return null;
  final stream = how == 'stream' ? r.streamRef : null;
  context.pushNamed(
    RoutesNames.createRoom,
    extra: {
      'name': pick.roomName,
      if (r.isMagnet) 'magnet': r.url else 'videoUrl': r.url,
      if (!r.isMagnet && how == 'stream') 'type': 'stream',
      if (stream != null) 'streamSource': stream.source,
      if (stream != null) 'streamRef': stream.ref,
      'category': isSeries ? 'series' : 'movies',
      'imdbId': imdbId,
      'thumbnail': poster,
    },
  );
  return null;
}
