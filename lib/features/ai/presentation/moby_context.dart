import '/features/favorites/presentation/bloc/catalog_favorites_cubit.dart';
import '/features/groups/presentation/bloc/groups_cubit.dart';
import '/injections/injection.dart';
import '/routes/routes_names.dart';
import '../data/moby_taste.dart';
import '../domain/moby.dart';
import 'moby_screen.dart';

/// Route of a page opened without a named route (Live TV).
const mobyLiveTvRoute = 'live-tv';

/// The page names as the app map calls them, by route.
const _pageNames = <String, String>{
  RoutesNames.groups: 'GROUPS TAB',
  RoutesNames.browse: 'BROWSE TAB',
  RoutesNames.favorites: 'FAVORITES TAB',
  RoutesNames.group: 'A GROUP PAGE',
  RoutesNames.createRoom: 'CREATE A ROOM',
  RoutesNames.room: 'INSIDE A ROOM',
  RoutesNames.browseDetail: 'A TITLE PAGE',
  RoutesNames.cinemaDetail: 'A TITLE PAGE',
  RoutesNames.downloads: 'DOWNLOADS PAGE',
  RoutesNames.cached: 'CACHED VIDEOS PAGE',
  RoutesNames.publicGroups: 'PUBLIC GROUPS',
  RoutesNames.releases: 'New releases',
  RoutesNames.recentReleases: 'Recent releases',
  RoutesNames.webBrowser: 'Browser',
  RoutesNames.subtitles: 'Download subtitle',
  mobyLiveTvRoute: 'LIVE TV',
};

/// What Moby is told about the page [route]: its name, what is on it and
/// what the user may do there. Names and counts only — no chat, no member
/// names, no invite codes or links.
MobyContext mobyContextFor(String route, {Map<String, String> params = const {}}) {
  final lines = <String>[];
  final groups = sl<GroupsCubit>().state.groups;
  switch (route) {
    case RoutesNames.groups:
      if (groups.isEmpty) {
        lines.add('The user has no groups yet.');
      } else {
        lines.add(
          'The user\'s groups: ${groups.take(12).map((g) => '${g.name} (${g.isOwner ? 'owner' : 'member'}, '
              '${g.memberCount} ${g.memberCount == 1 ? 'person' : 'people'})').join('; ')}',
        );
      }
    case RoutesNames.group:
      final group = sl<GroupsCubit>().state.byId(int.tryParse(params['id'] ?? ''));
      if (group != null) {
        lines.add('Group: ${group.name}, ${group.memberCount} ${group.memberCount == 1 ? 'person' : 'people'}.');
        lines.add(
          group.isOwner
              ? 'The user is the OWNER of this group: they may invite people, make it public, remove members, '
                    'rename it and delete it, and may move or delete any room in it.'
              : 'The user is a MEMBER of this group, not its owner: they may create rooms and leave the group, '
                    'but may not invite, remove members, rename or delete the group. Only the group owner can.',
        );
      }
    case RoutesNames.favorites:
      final saved = sl<CatalogFavoritesCubit>().state.items;
      lines.add(saved.isEmpty ? 'Nothing is saved here yet.' : '${saved.length} titles are saved here.');
  }
  final page = sl<MobyScreen>().read(route);
  if (page != null) lines.addAll(page.lines);
  return MobyContext(
    page: _pageNames[route] ?? '',
    screen: lines,
    offered: {...?page?.actions.keys},
  );
}

/// What the user watched (from the server, once a day) and saved, for Moby.
Future<MobyProfile> mobyProfile() async {
  final watched = await sl<MobyTaste>().watched();
  final favorites = sl<CatalogFavoritesCubit>().state.items.map((i) => i.name).where((n) => n.isNotEmpty);
  return MobyProfile(watched: watched, favorites: favorites.take(MobyProfile.maxTitles).toList());
}
