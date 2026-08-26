import 'package:get_it/get_it.dart';

import '/core/network/api_client.dart';
import '/logic/socket/socket_cubit.dart';
import '/logic/storage/key_value_storage.dart';
import '../data/datasources/meme_remote_datasource.dart';
import '../data/meme_file_store.dart';
import '../data/repositories/meme_repository_impl.dart';
import '../domain/repositories/meme_repository.dart';
import '../domain/services/meme_player.dart';
import '../presentation/bloc/meme_board_cubit.dart';
import '../presentation/bloc/meme_library_cubit.dart';

/// Registers the shared soundboard.
///
/// [MemeLibraryCubit], [MemePlayer] and [MemeFileStore] are app-lifetime
/// singletons — the library, the cached audio and the playing clips are the same
/// for the in-room board and the settings screen. [MemeBoardCubit] is a factory
/// instead: it is scoped to one room, so it is created with the room and closed
/// with it (which is what silences a clip when you leave).
Future<void> injectMemeSingletons(GetIt sl) async {
  final store = MemeFileStore();
  // Learn what is already downloaded before anything asks, so the board can show
  // cached/not-cached on its first frame.
  await store.init();
  sl.registerSingleton<MemeFileStore>(store);

  sl.registerLazySingleton<MemeRemoteDataSource>(
    () => MemeRemoteDataSourceImpl(sl<ApiClient>()),
  );
  sl.registerLazySingleton<MemeRepository>(
    () => MemeRepositoryImpl(
      sl<MemeRemoteDataSource>(),
      sl<MemeFileStore>(),
      sl<KeyValueStorage>(),
    ),
  );

  sl.registerLazySingleton<MemePlayer>(() => MemePlayer());

  sl.registerLazySingleton<MemeLibraryCubit>(
    () => MemeLibraryCubit(sl<MemeRepository>(), sl<MemePlayer>(), sl<SocketCubit>()),
  );
}

Future<void> injectMemeFactories(GetIt sl) async {
  sl.registerFactory<MemeBoardCubit>(
    () => MemeBoardCubit(sl<MemeLibraryCubit>(), sl<MemePlayer>(), sl<SocketCubit>()),
  );
}
