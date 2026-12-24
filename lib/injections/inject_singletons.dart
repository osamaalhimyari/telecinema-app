import '/features/event_theme/event_theme_service.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/foundation.dart';

import '/core/auth/auth_session.dart';
import '/core/config/app_config.dart';
import '/core/config/firebase_remote_config_source.dart';
import '/core/config/server_address.dart';
import '/core/config/server_config_service.dart';
import '/features/auth/data/datasources/auth_token_store.dart';
import '/features/auth/domain/entities/app_user.dart';
import '/core/device/device_approval.dart';
import '/core/device/device_identity.dart';
import '/core/network/api_client.dart';
import '/core/network/dio_api_client.dart';
import '/core/services/foreground_service_wiring.dart';
import '/core/services/locale_service.dart';
import '/core/services/theme_service.dart';
import '/features/browse/injections/browse_injection.dart';
import '/features/cache/injections/cache_injection.dart';
import '/features/cinema/injections/cinema_injection.dart';
import '/features/emojis/injections/emoji_injection.dart';
import '/features/favorites/injections/favorites_injection.dart';
import '/features/memes/injections/meme_injection.dart';
import '/features/ai/injections/ai_injection.dart';
import '/features/imdb/injections/imdb_injection.dart';
import '/features/app_update/injections/app_update_injection.dart';
import '/features/social_download/injections/social_download_injection.dart';
import '/features/auth/injections/auth_injection.dart';
import '/features/groups/injections/groups_injection.dart';
import '/features/operations/injections/operations_injection.dart';
import '/features/rooms/injections/rooms_injection.dart';
import '/features/releases/presentation/bloc/releases_cubit.dart';
import '/features/releases/releases_injection.dart';
import '/features/sources/injections/sources_injection.dart';
import '/features/topcinema/injections/topcinema_injection.dart';
import '/features/tv/injections/tv_injection.dart';
import '/features/subtitles/injections/subtitles_injection.dart';
import '/features/watch/injections/watch_injection.dart';
import '/features/emojis/presentation/bloc/emoji_catalog_cubit.dart';
import '/features/favorites/presentation/bloc/catalog_favorites_cubit.dart';
import '/features/groups/presentation/bloc/groups_cubit.dart';
import '/features/memes/presentation/bloc/meme_library_cubit.dart';
import '/features/operations/presentation/bloc/operations_cubit.dart';
import '/features/cache/data/cache_manager.dart';
import '/logic/auth/auth_cubit.dart';
import '/logic/auth/session_coordinator.dart';
import '/logic/favorites/favorites_cubit.dart';
import '/logic/identity/identity_cubit.dart';
import '/logic/localization/locale_cubit.dart';
import '/logic/socket/socket_cubit.dart';
import '/features/quick_messages/data/quick_messages_store.dart';
import '/features/push/data/push_service.dart';
import '/logic/storage/key_value_storage.dart';
import '/logic/storage/shared_prefs_storage.dart';
import '/logic/theme/theme_cubit.dart';

/// Long-lived singletons. Order matters: storage and the socket come up before
/// [IdentityCubit] (which needs both), and feature singletons register their
/// data layers on top of the shared [ApiClient] / [SocketCubit].
const _testServer = String.fromEnvironment('TC_TEST_SERVER');
const _testToken = String.fromEnvironment('TC_TEST_TOKEN');

Future<void> injectSingletons(GetIt sl) async {
  // ===== Locale + theme (HydratedCubits; storage is set up in main) =====
  final localeCubit = LocaleCubit();
  sl.registerSingleton<LocaleCubit>(localeCubit);
  sl.registerSingleton<LocaleService>(localeCubit);

  final themeCubit = ThemeCubit();
  sl.registerSingleton<ThemeCubit>(themeCubit);
  sl.registerSingleton<ThemeService>(themeCubit);

  // ===== Realtime socket — generic Socket.IO client, shared by all features.
  sl.registerSingleton<SocketCubit>(SocketCubit());

  // ===== Storage =====
  final prefs = await SharedPreferences.getInstance();
  sl.registerLazySingleton<KeyValueStorage>(() => SharedPrefsStorage(prefs));
  // Push notifications (Firebase Cloud Messaging).
  sl.registerLazySingleton<PushService>(
    () => PushService(sl<ApiClient>(), sl<KeyValueStorage>()),
  );

  // Quick messages: the user's saved one-press chat texts (same in every room),
  // synced with the account; started / cleared by the SessionCoordinator.
  sl.registerLazySingleton<QuickMessagesStore>(
    () => QuickMessagesStore(sl<KeyValueStorage>(), sl<ApiClient>()),
  );

  // ===== Device identity (stable per-install id → X-Device-Id header) =====
  // Built and its id published to the holder *before* the network layer, so the
  // Dio interceptor always has it to stamp on requests.
  final deviceIdentity = DeviceIdentity(sl<KeyValueStorage>());
  // Await the persist so the id is durably on disk before any request uses it.
  DeviceIdHolder.current = await deviceIdentity.ensure();
  // Device approval: the phone's own id and name, sent with every request.
  await DeviceApproval.load();
  sl.registerSingleton<DeviceIdentity>(deviceIdentity);

  // Test builds only: `--dart-define=TC_TEST_SERVER=… --dart-define=TC_TEST_TOKEN=…`
  // signs the app in to a local test server (bin/e2e_server.ts on the server)
  // without Google. Compiled out of release builds.
  if (kDebugMode && _testToken.isNotEmpty && AppConfig.isValidUrl(_testServer)) {
    await AuthTokenStore().save(_testToken, const AppUser(id: 1, name: 'Test User', email: 'tester@test.local'));
  }

  // The server address, set before the network layer is built so REST,
  // Socket.IO and media URLs all target it from launch. Only saved values are
  // read here (no network): debug TC_TEST_SERVER, else a custom address from
  // Settings, else the one from Firebase Remote Config, else the built-in one.
  final serverConfig = ServerConfigService(
    storage: sl<KeyValueStorage>(),
    source: FirebaseRemoteConfigSource(),
    debugServer: ServerAddress.debugServer(debugMode: kDebugMode),
  );
  await serverConfig.applySaved();
  sl.registerSingleton<ServerConfigService>(serverConfig);

  // ===== Network =====
  sl.registerLazySingleton<ApiClient>(() => DioApiClient());
  // The event theme switched on in Admin → Themes on the site.
  sl.registerLazySingleton<EventThemeService>(
    () => EventThemeService(sl<KeyValueStorage>(), fetch: EventThemeService.fetchWith(sl<ApiClient>())),
  );

  // The server cannot be reached: ask Remote Config for a new address. After
  // a change the socket is opened again on the new address.
  DioApiClient.recoverServer = serverConfig.recover;
  sl<SocketCubit>().onConnectFailed = serverConfig.recover;
  serverConfig.onSwitched.add((_) {
    final socket = sl<SocketCubit>();
    if (socket.rawSocket != null) {
      socket.connect(url: AppConfig.socketBaseUrl, auth: AuthSession.socketAuth);
    }
  });

  // ===== Account session (Google sign-in → API token) =====
  // Right after the network layer: AuthCubit installs the 401/blocked hooks the
  // API client reports to.
  await injectAuthSingletons(sl);

  // ===== Identity (display name → set_name) =====
  sl.registerSingleton<IdentityCubit>(
    IdentityCubit(sl<KeyValueStorage>(), sl<SocketCubit>()),
  );

  // ===== Favorites + recently-watched (local, slug-keyed) =====
  sl.registerSingleton<FavoritesCubit>(FavoritesCubit(sl<KeyValueStorage>()));

  // ===== Feature singletons =====
  // Server-driven reaction catalogue (emoji palette + vibration patterns).
  // Registered before rooms/watch, which both read it: the create-room palette
  // and every room's reaction bar and haptics.
  await injectEmojiSingletons(sl);
  // The signed-in user's groups (first tab, create-room picker, favorites).
  await injectGroupsSingletons(sl);
  // Shared soundboard (clip library + on-device audio cache + player).
  await injectMemeSingletons(sl);
  await injectRoomsSingletons(sl);
  await injectWatchSingletons(sl);
  await injectBrowseSingletons(sl);
  await injectFavoritesSingletons(sl);
  // Isolated EgyBest catalogue → on-device resolve → direct-download room.
  await injectCinemaSingletons(sl);
  // On-device video cache (download-before-watch + offline playback).
  await injectCacheSingletons(sl);
  await injectTopcinemaSingletons(sl);
  // Isolated IMDb ratings dashboard source — on-device GraphQL, series only.
  await injectImdbSingletons(sl);
  await injectAiSingletons(sl);
  await injectSourcesSingletons(sl);
  await injectReleasesSingletons(sl);
  // Isolated live-TV catalogue (YacineTV tree) → on-device native player.
  await injectTvSingletons(sl);
  await injectSubtitlesSingletons(sl);
  await injectOperationsSingletons(sl);
  // In-app updates — checks the server for a newer APK, downloads + installs it.
  await injectAppUpdateSingletons(sl);

  // Downloads page: YouTube, Instagram, TikTok… through yt-dlp on the phone.
  await injectSocialDownloadSingletons(sl);

  // Android foreground service: keeps the process (and its in-flight transfers)
  // alive while backgrounded. Must run last — it binds to the cache + operations
  // singletons registered above. No-op off Android.
  wireForegroundService(sl);

  // Starts/stops the per-user features on sign-in/out. Registered last: it
  // needs every feature singleton above.
  sl.registerSingleton<SessionCoordinator>(
    SessionCoordinator(
      auth: sl<AuthCubit>(),
      socket: sl<SocketCubit>(),
      identity: sl<IdentityCubit>(),
      groups: sl<GroupsCubit>(),
      catalogFavorites: sl<CatalogFavoritesCubit>(),
      releases: sl<ReleasesCubit>(),
      operations: sl<OperationsCubit>(),
      emojis: sl<EmojiCatalogCubit>(),
      memes: sl<MemeLibraryCubit>(),
      roomStars: sl<FavoritesCubit>(),
      cache: sl<CacheManager>(),
      storage: sl<KeyValueStorage>(),
      push: sl<PushService>(),
      quickMessages: sl<QuickMessagesStore>(),
    )..start(),
  );
}
