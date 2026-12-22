import '/logic/storage/shared_prefs_storage.dart';
import 'package:get_it/get_it.dart';

import '/core/network/api_client.dart';
import '/logic/socket/socket_cubit.dart';
import '/logic/storage/key_value_storage.dart';
import '../data/datasources/emoji_local_datasource.dart';
import '../data/datasources/emoji_remote_datasource.dart';
import '../data/repositories/emoji_repository_impl.dart';
import '../domain/repositories/emoji_repository.dart';
import '../domain/services/reaction_haptics.dart';
import '../presentation/bloc/emoji_catalog_cubit.dart';

/// Registers the server-driven reaction catalogue.
///
/// Both the cubit and [ReactionHaptics] are app-lifetime singletons: the
/// create-room palette, every room's reaction bar and the vibration player all
/// read the same catalogue, so there is exactly one source of truth.
Future<void> injectEmojiSingletons(GetIt sl) async {
  sl.registerLazySingleton<EmojiRemoteDataSource>(
    () => EmojiRemoteDataSourceImpl(sl<ApiClient>()),
  );
  sl.registerLazySingleton<EmojiLocalDataSource>(
    () => EmojiLocalDataSourceImpl(sl<KeyValueStorage>()),
  );
  sl.registerLazySingleton<EmojiRepository>(
    () => EmojiRepositoryImpl(sl<EmojiRemoteDataSource>(), sl<EmojiLocalDataSource>()),
  );

  sl.registerLazySingleton<ReactionHaptics>(
    () => ReactionHaptics(
      enabled: sl<KeyValueStorage>().getBool(StorageKeys.emojiVibration) ?? true,
      onEnabledChanged: (on) => sl<KeyValueStorage>().setBool(StorageKeys.emojiVibration, on),
    ),
  );

  sl.registerLazySingleton<EmojiCatalogCubit>(
    () => EmojiCatalogCubit(sl<EmojiRepository>(), sl<ReactionHaptics>(), sl<SocketCubit>()),
  );
}
