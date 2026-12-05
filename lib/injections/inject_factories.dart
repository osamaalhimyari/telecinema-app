import 'package:get_it/get_it.dart';

import '/features/browse/injections/browse_injection.dart';
import '/features/cinema/injections/cinema_injection.dart';
import '/features/discover/injections/discover_injection.dart';
import '/features/groups/injections/groups_injection.dart';
import '/features/memes/injections/meme_injection.dart';
import '/features/rooms/injections/rooms_injection.dart';
import '/features/subtitles/injections/subtitles_injection.dart';
import '/features/tv/injections/tv_injection.dart';
import '/features/watch/injections/watch_injection.dart';

/// Short-lived bloc/cubit factories — a fresh instance every time a page opens.
Future<void> initFactories(GetIt sl) async {
  await injectGroupsFactories(sl);
  await injectRoomsFactories(sl);
  await injectWatchFactories(sl);
  // Room-scoped soundboard — created with a room, closed with it.
  await injectMemeFactories(sl);
  await injectBrowseFactories(sl);
  await injectCinemaFactories(sl);
  await injectDiscoverFactories(sl);
  await injectTvFactories(sl);
  await injectSubtitlesFactories(sl);
}
