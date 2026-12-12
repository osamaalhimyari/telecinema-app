import 'dart:async';

import '/core/auth/auth_session.dart';
import '/features/push/data/push_service.dart';
import '/core/config/app_config.dart';
import '/features/cache/data/cache_manager.dart';
import '/features/emojis/presentation/bloc/emoji_catalog_cubit.dart';
import '/features/favorites/presentation/bloc/catalog_favorites_cubit.dart';
import '/features/groups/presentation/bloc/groups_cubit.dart';
import '/features/memes/presentation/bloc/meme_library_cubit.dart';
import '/features/releases/presentation/bloc/releases_cubit.dart';
import '/features/operations/presentation/bloc/operations_cubit.dart';
import '/features/quick_messages/data/quick_messages_store.dart';
import '/logic/favorites/favorites_cubit.dart';
import '/logic/identity/identity_cubit.dart';
import '/logic/socket/socket_cubit.dart';
import '/logic/storage/key_value_storage.dart';
import '/logic/storage/shared_prefs_storage.dart';
import 'auth_cubit.dart';
import 'auth_state.dart';

/// Starts the per-user features when someone signs in and wipes them when they
/// sign out, so nothing calls the private API before there is a token and a
/// second account on the same device never sees the first one's data.
///
/// Before accounts these loads ran straight from `main.dart` at launch.
class SessionCoordinator {
  SessionCoordinator({
    required this.auth,
    required this.socket,
    required this.identity,
    required this.groups,
    required this.catalogFavorites,
    required this.releases,
    required this.operations,
    required this.emojis,
    required this.memes,
    required this.roomStars,
    required this.cache,
    required this.storage,
    required this.push,
    required this.quickMessages,
  }) {
    AuthSession.beforeSignOut = push.beforeSignOut;
  }

  final AuthCubit auth;
  final SocketCubit socket;
  final IdentityCubit identity;
  final GroupsCubit groups;
  final CatalogFavoritesCubit catalogFavorites;
  final ReleasesCubit releases;
  final OperationsCubit operations;
  final EmojiCatalogCubit emojis;
  final MemeLibraryCubit memes;
  final FavoritesCubit roomStars;
  final CacheManager cache;
  final KeyValueStorage storage;
  final PushService push;
  final QuickMessagesStore quickMessages;

  StreamSubscription<AuthState>? _sub;
  int? _userId;
  String? _token;

  void start() {
    _sub ??= auth.stream.listen(_onAuth);
    _onAuth(auth.state);
  }

  void _onAuth(AuthState s) {
    if (s.isSignedIn) {
      final user = s.user!;
      if (_userId != user.id) {
        _userId = user.id;
        _token = AuthSession.token;
        _onSignedIn(user.id, user.name);
      } else if (_token != AuthSession.token) {
        // Same account, new token (silent re-auth): the open socket still
        // carries the old one — reopen it with the new handshake.
        _token = AuthSession.token;
        _reconnectSocket();
      }
    } else if (s.status == AuthStatus.signedOut && _userId != null) {
      _userId = null;
      _token = null;
      _onSignedOut();
    }
  }

  void _onSignedIn(int userId, String accountName) {
    identity.useAccountName(accountName);
    quickMessages.onSignedIn(userId);
    groups.load();
    catalogFavorites.load();
    releases.load();
    operations.start();
    emojis.load();
    memes.load();
    push.onSignedIn();
  }

  Future<void> _onSignedOut() async {
    socket.closeConnection();
    groups.reset();
    catalogFavorites.reset();
    releases.reset();
    operations.stop();
    roomStars.clear();
    // The list is cached per user id, so it is only dropped from memory.
    quickMessages.onSignedOut();
    await identity.clear();
    // Downloaded / attached videos belong to the account that fetched them.
    await cache.deleteAll();
    for (final key in storage.keys().toList()) {
      final perUser =
          StorageKeys.perUserKeys.contains(key) ||
          StorageKeys.perUserPrefixes.any(key.startsWith);
      if (perUser) await storage.remove(key);
    }
  }

  void _reconnectSocket() {
    if (!socket.isConnected) return;
    socket.closeConnection();
    socket.connect(url: AppConfig.socketBaseUrl, auth: AuthSession.socketAuth);
  }

  Future<void> dispose() async => _sub?.cancel();
}
