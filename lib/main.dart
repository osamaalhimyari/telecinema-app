import '/features/event_theme/event_effects.dart';
import '/features/event_theme/event_theme_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart';

import 'package:material_ui/material_ui.dart';

import 'core/theme/app_theme.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import 'src/rust/frb_generated.dart';

import 'core/app_info.dart';
import 'core/config/server_config_service.dart';
import 'core/localization/lang/ar_ar.dart';
import 'core/localization/lang/en_us.dart';
import 'core/localization/translation_keys.dart';
import 'core/constants/app_constants.dart';
import 'core/localization/app_localizations.dart';
import 'core/services/crash_reporting.dart';
import 'core/services/locale_service.dart';
import 'core/services/theme_service.dart';
import 'features/ai/presentation/moby_everywhere.dart';
import 'features/social_download/data/share_in_service.dart';
import 'features/social_download/data/social_dl_channel.dart';
import 'features/app_update/presentation/bloc/app_update_cubit.dart';
import 'features/app_update/presentation/widgets/update_gate.dart';
import 'features/device_gate/device_gate.dart';
import 'features/emojis/presentation/bloc/emoji_catalog_cubit.dart';
import 'features/memes/presentation/bloc/meme_library_cubit.dart';
import 'features/favorites/presentation/bloc/catalog_favorites_cubit.dart';
import 'features/groups/presentation/bloc/groups_cubit.dart';
import 'features/releases/presentation/bloc/releases_cubit.dart';
import 'logic/auth/auth_cubit.dart';
import 'logic/auth/auth_state.dart';
import 'logic/storage/key_value_storage.dart';
import 'features/operations/presentation/bloc/operations_cubit.dart';
import 'injections/injection.dart';
import 'logic/favorites/favorites_cubit.dart';
import 'logic/identity/identity_cubit.dart';
import 'logic/localization/locale_cubit.dart';
import 'logic/localization/locale_state.dart';
import 'logic/socket/socket_cubit.dart';
import 'logic/theme/theme_cubit.dart';
import 'logic/theme/theme_state.dart';
import 'routes/routers.dart';
import 'package:firebase_core/firebase_core.dart';
import 'features/push/data/push_service.dart';
import 'firebase_options.dart';
import '/core/network/api_client.dart';
import '/logic/preferences/preference_sync.dart';

/// App Check proves to Google that a request comes from this app. Google
/// refuses the AI service (Moby) without it. Release builds use Play
/// Integrity; debug builds print a debug token in the log, to be added in the
/// Firebase console (App Check > Apps > Manage debug tokens).
/// A failure here only leaves Moby switched off: the app still opens.
Future<void> _activateAppCheck() async {
  if (kIsWeb) return;
  try {
    await FirebaseAppCheck.instance.activate(
      providerAndroid: kDebugMode
          ? const AndroidDebugProvider()
          : const AndroidPlayIntegrityProvider(),
    );
  } catch (e) {
    debugPrint('App Check could not start — Moby stays off: $e');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized(); // libmpv backend for the video player

  // ...

  // Firebase: push notifications and crash reports. Guarded like the steps
  // below: without it the app still opens, with those two switched off.
  var firebaseReady = false;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    firebaseReady = true;
    await initCrashReporting();
    await _activateAppCheck();
  } catch (e) {
    debugPrint('Firebase init failed — push and crash reports disabled: $e');
  }
  // Embedded librqbit torrent engine (native only — no wasm build for web).
  //
  // Guarded: if the Rust library is missing from the build (a toolchain
  // problem — e.g. an APK produced on a machine without rustup) this used to
  // throw out of main() before runApp, leaving the app frozen on the native
  // splash with no error anywhere. Torrents failing is recoverable; the app
  // not opening is not — so log it and keep booting with torrents disabled.
  if (!kIsWeb) {
    try {
      await RustLib.init();
    } catch (e) {
      debugPrint('RustLib init failed — torrent engine disabled: $e');
    }
  }

  // Any other startup failure: show it instead of hanging on the splash.
  try {
    HydratedBloc.storage = await HydratedStorage.build(
      storageDirectory: HydratedStorageDirectory(
        (await getApplicationDocumentsDirectory()).path,
      ),
    );
    await initDependencies();
    await AppInfo.init();
  } catch (e, s) {
    debugPrint('Startup failed: $e\n$s');
    runApp(_StartupErrorApp(error: '$e'));
    return;
  }

  // Push notifications: pressing one opens its room (the router's auth gate
  // replays the link after the session is restored).
  sl<PushService>()
    ..language = (() => sl<LocaleCubit>().state.locale.languageCode)
    ..openLabel = (() =>
        sl<LocaleCubit>().state.locale.languageCode == 'ar' ? 'فتح' : 'Open')
    ..openRoom = ((slug) => router.push('/room/${Uri.encodeComponent(slug)}'))
    ..openTitle = ((type, id) {
      router.push(
        '/title/${Uri.encodeComponent(type)}/${Uri.encodeComponent(id)}',
      );
      sl<ReleasesCubit>().load();
    })
    ..onRelease = (() => sl<ReleasesCubit>().load())
    // The push carries no settings; they are read from Firebase Remote Config.
    ..onConfigRefresh = (() => sl<ServerConfigService>().refresh(force: true));
  if (firebaseReady) sl<PushService>().start();

  // Server address from Firebase Remote Config: the saved one is already in
  // use; this checks for a newer one in the background.
  sl<ServerConfigService>()
    ..onCustomServerDown = _tellCustomServerDown
    ..start();

  // Language + theme live on the account too (all devices, push language).
  PreferenceSync(
    sl<ApiClient>(),
    sl<AuthCubit>(),
    sl<LocaleCubit>(),
    sl<ThemeCubit>(),
  ).start();

  // Restore the account session; the router shows a splash until it settles.
  sl<AuthCubit>().restore();

  runApp(const App());

  // A link shared to TeleCinema while signed out, or a download notification,
  // opens the Downloads page (after sign-in when signed out). Started after
  // the first frame so the router is mounted when a link arrives at launch.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    ShareInService(
      onLink: (url) => router.push(
        url == ShareInService.openDownloads
            ? '/downloads'
            : '/downloads?url=${Uri.encodeQueryComponent(url)}',
      ),
    ).start();
    // The share window downloads straight away only for a signed-in user.
    final channel = sl<SocialDlChannel>();
    final auth = sl<AuthCubit>();
    bool signedIn(AuthState s) => s.status == AuthStatus.signedIn;
    channel.setSignedIn(signedIn(auth.state));
    auth.stream.map(signedIn).distinct().listen(channel.setSignedIn);
  });
}

/// The custom server typed in Settings stopped answering while the official
/// one works: say so, and offer to go back to the official server.
void _tellCustomServerDown() {
  final messenger = sl<PushService>().messengerKey.currentState;
  if (messenger == null) return;
  final text = sl<LocaleCubit>().state.locale.languageCode == 'ar'
      ? arAr
      : enUs;
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 12),
      content: Text(text[TranslationKeys.customServerDown] ?? ''),
      action: SnackBarAction(
        label: text[TranslationKeys.customServerUseOfficial] ?? '',
        onPressed: () => sl<ServerConfigService>().useOfficial(),
      ),
    ),
  );
}

/// Last-resort screen when startup itself fails. A readable error beats the
/// eternal native splash it replaces — the user can screenshot it, and we can
/// fix it.
class _StartupErrorApp extends StatelessWidget {
  const _StartupErrorApp({required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF0B1120),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: Color(0xFFF87171),
                  size: 48,
                ),
                const SizedBox(height: 16),
                const Text(
                  'TeleCinema could not start',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  error,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF94A0B8),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<LocaleCubit>.value(value: sl<LocaleCubit>()),
        BlocProvider<ThemeCubit>.value(value: sl<ThemeCubit>()),
        BlocProvider<SocketCubit>.value(value: sl<SocketCubit>()),
        BlocProvider<IdentityCubit>.value(value: sl<IdentityCubit>()),
        BlocProvider<FavoritesCubit>.value(value: sl<FavoritesCubit>()),
        BlocProvider<AuthCubit>.value(value: sl<AuthCubit>()),
        // Per-user cubits below are started by SessionCoordinator on sign-in
        // (they call the private API) and reset on sign-out.
        BlocProvider<GroupsCubit>.value(value: sl<GroupsCubit>()),
        BlocProvider<CatalogFavoritesCubit>.value(
          value: sl<CatalogFavoritesCubit>(),
        ),
        BlocProvider<ReleasesCubit>.value(value: sl<ReleasesCubit>()),
        BlocProvider<OperationsCubit>.value(value: sl<OperationsCubit>()),
        // App-lifetime updater — checks for a newer build on launch.
        BlocProvider<AppUpdateCubit>.value(
          value: sl<AppUpdateCubit>()..check(),
        ),
        // Reaction catalogue + shared soundboard: loaded on sign-in (their
        // routes need the token). The bundled palette draws until then.
        BlocProvider<EmojiCatalogCubit>.value(value: sl<EmojiCatalogCubit>()),
        BlocProvider<MemeLibraryCubit>.value(value: sl<MemeLibraryCubit>()),
      ],
      child: BlocBuilder<LocaleCubit, LocaleState>(
        builder: (context, localeState) {
          return BlocBuilder<ThemeCubit, ThemeState>(
            builder: (context, _) => ListenableBuilder(
              listenable: sl<EventThemeService>(),
              builder: (context, _) {
                final themeService = sl<ThemeService>();
                final eventTheme = sl<EventThemeService>().theme;
                return MaterialApp.router(
                  title: AppConstants.appName,
                  debugShowCheckedModeBanner: false,
                  themeMode: themeService.themeMode,
                  // Rebuilt with the language: Arabic uses the Cairo font.
                  // The active event theme's colours on top, when there is one.
                  theme: AppTheme.build(
                    false,
                    arabic: localeState.locale.languageCode == 'ar',
                    event: eventTheme?.palette(false),
                  ),
                  darkTheme: AppTheme.build(
                    true,
                    arabic: localeState.locale.languageCode == 'ar',
                    event: eventTheme?.palette(true),
                  ),
                  locale: localeState.locale,
                  supportedLocales: sl<LocaleService>().supportedLocales,
                  localizationsDelegates: const [
                    AppLocalizations.delegate,
                    GlobalMaterialLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                    GlobalCupertinoLocalizations.delegate,
                  ],
                  routerConfig: router,
                  scaffoldMessengerKey: sl<PushService>().messengerKey,
                  // Paints a blocking gate over the app when an update is forced.
                  // A second gate covers it while this device waits for approval
                  // or is blocked (Admin → Devices on the site).
                  // Inside both gates: Moby's floating button, on every page.
                  // Over everything: the event theme's effects (never on the video).
                  builder: (context, child) => EventEffects(
                    service: sl<EventThemeService>(),
                    top: mobyRouteWatch.top,
                    hidden: effectsHiddenOn,
                    child: UpdateGate(
                      child: DeviceGate(
                        child: BlocBuilder<AuthCubit, AuthState>(
                          buildWhen: (a, b) =>
                              (a.user == null) != (b.user == null),
                          builder: (context, auth) => MobyEverywhere(
                            router: router,
                            watch: mobyRouteWatch,
                            navigatorKey: rootNavigatorKey,
                            storage: sl<KeyValueStorage>(),
                            signedIn: auth.user != null,
                            child: child ?? const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
