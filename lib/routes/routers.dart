import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '/features/ai/presentation/moby_everywhere.dart';
import '/features/auth/presentation/pages/login_page.dart';
import '/features/releases/presentation/pages/releases_page.dart';
import '/features/auth/presentation/pages/splash_page.dart';
import '/features/groups/presentation/pages/group_page.dart';
import '/features/groups/presentation/pages/groups_page.dart';
import '/features/groups/presentation/pages/join_group_page.dart';
import '/features/groups/presentation/pages/public_groups_page.dart';
import '/injections/injection.dart';
import '/logic/auth/auth_cubit.dart';
import '/logic/auth/auth_state.dart';

import '/features/browse/domain/entities/catalog_item.dart';
import '/features/browse/presentation/pages/detail_page.dart';
import '/features/cache/presentation/pages/cached_videos_page.dart';
import '/features/cinema/domain/entities/cinema_item.dart';
import '/features/cinema/presentation/pages/cinema_detail_page.dart';
import '/features/discover/presentation/pages/discover_page.dart';
import '/features/discover/presentation/pages/recent_releases_page.dart';
import '/features/favorites/presentation/pages/favorites_page.dart';
import '/features/shell/main_shell.dart';
import '/features/social_download/presentation/pages/downloads_page.dart';
import '/features/web_browser/presentation/pages/web_browser_page.dart';
// import '/features/tv/presentation/pages/tv_groups_page.dart';
import '../features/rooms/domain/entities/room.dart';
import '../features/rooms/presentation/pages/copy_room_page.dart';
import '../features/rooms/presentation/pages/create_room_page.dart';
import '../features/subtitles/presentation/pages/subtitles_page.dart';
import '../features/watch/presentation/pages/room_page.dart';
import 'routes_names.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>();

/// The app's main navigator: Moby's floating button opens its helper on it.
final rootNavigatorKey = _rootNavigatorKey;

/// Tells Moby's floating button which page is on top.
final mobyRouteWatch = MobyRouteWatch();

/// Re-runs the router's redirect whenever the auth state changes.
class _AuthRefresh extends ChangeNotifier {
  _AuthRefresh(Stream<AuthState> stream) {
    _sub = stream.listen((_) => notifyListeners());
  }

  late final StreamSubscription<AuthState> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

/// A deep link opened while signed out (a room or invite link), replayed once
/// the user signs in.
String? _pendingLocation;

/// Auth gate: splash while the session is restored, the login page while
/// signed out, everything else only when signed in.
String? _authRedirect(BuildContext context, GoRouterState state) {
  final status = sl<AuthCubit>().state.status;
  final loc = state.matchedLocation;
  final atGate = loc == '/login' || loc == '/splash';

  switch (status) {
    case AuthStatus.unknown:
      if (!atGate && loc != '/') _pendingLocation ??= state.uri.toString();
      return loc == '/splash' ? null : '/splash';
    case AuthStatus.signedOut:
      if (!atGate && loc != '/') _pendingLocation = state.uri.toString();
      return loc == '/login' ? null : '/login';
    case AuthStatus.signedIn:
      if (!atGate) return null;
      final next = _pendingLocation ?? '/';
      _pendingLocation = null;
      return next;
  }
}

/// Single [GoRouter] for the app. The three tabs (Groups / Browse / Favorites)
/// live inside a [StatefulShellRoute] under [MainShell]; a group, create-room,
/// the player and title details are pushed on the root navigator, above the
/// bottom bar. Every route except splash/login requires a signed-in account
/// ([_authRedirect]); password rooms still use the in-page unlock overlay.
final router = GoRouter(
  navigatorKey: _rootNavigatorKey,
  observers: [mobyRouteWatch],
  initialLocation: '/',
  refreshListenable: _AuthRefresh(sl<AuthCubit>().stream),
  redirect: _authRedirect,
  routes: [
    GoRoute(
      name: RoutesNames.splash,
      path: '/splash',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, _) => const SplashPage(),
    ),
    GoRoute(
      name: RoutesNames.login,
      path: '/login',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, _) => const LoginPage(),
    ),
    StatefulShellRoute.indexedStack(
      builder: (_, _, navigationShell) =>
          MainShell(navigationShell: navigationShell),
      branches: [
        // Branch order MUST match the destination order in [MainShell]:
        // Groups · Browse · Favorites.
        StatefulShellBranch(
          routes: [
            GoRoute(
              name: RoutesNames.groups,
              path: '/',
              builder: (_, _) => const GroupsPage(),
            ),
          ],
        ),
        // Live TV — isolated YacineTV catalogue (groups → channels → on-device
        // player). Drill-down + player pages push on the root navigator.
        // StatefulShellBranch(
        //   routes: [
        //     GoRoute(
        //       name: RoutesNames.tv,
        //       path: '/tv',
        //       builder: (_, _) => const TvGroupsPage(),
        //     ),
        //   ],
        // ),
        // Browse — the unified tab: one grid merging the IMDB (Cinemeta) and
        // Cinema (EgyBest) catalogues. Each card opens its own detail page.
        StatefulShellBranch(
          routes: [
            GoRoute(
              name: RoutesNames.browse,
              path: '/browse',
              builder: (_, _) => const DiscoverPage(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              name: RoutesNames.favorites,
              path: '/favorites',
              builder: (_, _) => const FavoritesPage(),
            ),
          ],
        ),
        // YouTube browsing/search is intentionally not exposed in this app — the
        // only YouTube entry point is the "YouTube" room type in Create Room.
      ],
    ),

    // ----- Full-screen routes (root navigator, above the shell) -----
    GoRoute(
      name: RoutesNames.group,
      path: '/group/:id',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, state) =>
          GroupPage(groupId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0),
    ),
    // Invite link (`https://<host>/join/<code>`, also opened via app links).
    GoRoute(
      name: RoutesNames.joinGroup,
      path: '/join/:code',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, state) => JoinGroupPage(code: state.pathParameters['code'] ?? ''),
    ),
    GoRoute(
      name: RoutesNames.publicGroups,
      path: '/groups/public',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, _) => const PublicGroupsPage(),
    ),
    // Copy-room share link (`https://<host>/r/<token>`, also opened via app
    // links). Signed out, it is replayed after sign-in like `/join/:code`.
    GoRoute(
      name: RoutesNames.copyRoom,
      path: '/r/:token',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, state) => CopyRoomPage(token: state.pathParameters['token'] ?? ''),
    ),
    GoRoute(
      name: RoutesNames.createRoom,
      path: '/create',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, state) {
        final extra = state.extra;
        final prefill = extra is Map ? extra : const {};
        return CreateRoomPage(
          initialName: prefill['name'] as String?,
          initialMagnet: prefill['magnet'] as String?,
          initialVideoUrl: prefill['videoUrl'] as String?,
          initialYoutubeUrl: prefill['youtubeUrl'] as String?,
          initialCategory: prefill['category'] as String?,
          initialImdbId: prefill['imdbId'] as String?,
          initialMaxHeight: prefill['maxHeight'] as int?,
          initialThumbnail: prefill['thumbnail'] as String?,
          initialGroupId: prefill['groupId'] as int?,
          initialType: prefill['type'] as String?,
          initialStreamSource: prefill['streamSource'] as String?,
          initialStreamRef: prefill['streamRef'] as String?,
          targetSlug: prefill['targetSlug'] as String?,
          streamOnly: prefill['streamOnly'] == true,
        );
      },
    ),
    GoRoute(
      name: RoutesNames.room,
      path: '/room/:slug',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, state) => RoomPage(
        slug: state.pathParameters['slug'] ?? '',
        initialRoom: state.extra is Room ? state.extra as Room : null,
      ),
    ),
    GoRoute(
      name: RoutesNames.releases,
      path: '/releases',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, _) => const ReleasesPage(),
    ),
    GoRoute(
      name: RoutesNames.cached,
      path: '/cached',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, _) => const CachedVideosPage(),
    ),
    GoRoute(
      name: RoutesNames.downloads,
      path: '/downloads',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, state) => DownloadsPage(initialUrl: state.uri.queryParameters['url']),
    ),
    GoRoute(
      name: RoutesNames.subtitles,
      path: '/room/:slug/subtitles',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, state) {
        final extra = state.extra is Map ? state.extra as Map : const {};
        return SubtitlesPage(
          slug: state.pathParameters['slug'] ?? '',
          imdbId: extra['imdbId'] as String?,
          title: extra['title'] as String?,
          release: extra['release'] as String?,
          magnet: extra['magnet'] as String?,
          canShare: extra['canShare'] == true,
        );
      },
    ),
    GoRoute(
      name: RoutesNames.browseDetail,
      path: '/title/:type/:id',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, state) => DetailPage(
        type: state.pathParameters['type'] ?? 'movie',
        id: state.pathParameters['id'] ?? '',
        initial: state.extra is CatalogItem ? state.extra as CatalogItem : null,
        // Opened from a room to fetch a link for a new video: the picked
        // link is handed back instead of creating a room.
        pickMode: state.uri.queryParameters['pick'] == '1',
      ),
    ),
    GoRoute(
      name: RoutesNames.cinemaDetail,
      path: '/cinema/title/:type/:id',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, state) => CinemaDetailPage(
        type: state.pathParameters['type'] ?? 'movie',
        id: state.pathParameters['id'] ?? '',
        initial: state.extra is CinemaItem ? state.extra as CinemaItem : null,
      ),
    ),
    GoRoute(
      name: RoutesNames.webBrowser,
      path: '/web',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, _) => const WebBrowserPage(),
    ),
    GoRoute(
      name: RoutesNames.recentReleases,
      path: '/recent-releases',
      parentNavigatorKey: _rootNavigatorKey,
      builder: (_, _) => const RecentReleasesPage(),
    ),
  ],
);
