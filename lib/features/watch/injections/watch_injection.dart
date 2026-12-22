import '/features/ai/domain/moby.dart';
import 'package:get_it/get_it.dart';

import '/core/livetv/live_stream_resolver.dart';
import '/core/network/api_client.dart';
import '/features/rooms/domain/usecases/delete_room_usecase.dart';
import '/features/rooms/domain/usecases/get_room_usecase.dart';
import '/features/rooms/domain/usecases/unlock_room_usecase.dart';
import '/features/rooms/domain/usecases/upload_subtitle_usecase.dart';
import '/features/rooms/domain/usecases/upload_voice_usecase.dart';
import '/features/cache/data/cache_manager.dart';
import '/features/emojis/domain/services/reaction_haptics.dart';
import '/logic/favorites/favorites_cubit.dart';
import '/logic/identity/identity_cubit.dart';
import '/logic/socket/socket_cubit.dart';
import '/logic/storage/key_value_storage.dart';
import '../data/datasources/room_extras_remote_datasource.dart';
import '../data/datasources/torrent_engine.dart';
import '../data/datasources/watch_socket_datasource.dart';
import '../data/repositories/watch_repository_impl.dart';
import '../domain/repositories/watch_repository.dart';
import '../presentation/bloc/voice/voice_cubit.dart';
import '../presentation/bloc/watch_cubit.dart';
import '../data/camera/camera_video_channel.dart';
import '../presentation/bloc/camera/camera_cubit.dart';

/// The socket datasource + repository are singletons — there is only one room
/// open at a time and one shared connection, so re-using the same instance
/// across rooms keeps a single set of stream controllers alive. Both
/// [WatchCubit] and [VoiceCubit] are page-scoped factories that share it.
Future<void> injectWatchSingletons(GetIt sl) async {
  sl.registerLazySingleton<WatchSocketDataSource>(
    () => WatchSocketDataSource(sl<SocketCubit>(), sl<IdentityCubit>()),
  );
  sl.registerLazySingleton<WatchRepository>(
    () => WatchRepositoryImpl(sl<WatchSocketDataSource>()),
  );
  sl.registerLazySingleton<RoomExtrasRemoteDataSource>(
    () => RoomExtrasRemoteDataSource(sl<ApiClient>()),
  );
  // Process-wide embedded torrent engine (librqbit). One instance for the app:
  // the Rust engine is a global, started lazily on the first torrent room.
  sl.registerLazySingleton<TorrentEngine>(() => TorrentEngine());
}

Future<void> injectWatchFactories(GetIt sl) async {
  sl.registerFactory<WatchCubit>(
    () => WatchCubit(
      sl<WatchRepository>(),
      sl<GetRoomUseCase>(),
      sl<UnlockRoomUseCase>(),
      sl<DeleteRoomUseCase>(),
      sl<UploadSubtitleUseCase>(),
      sl<UploadVoiceUseCase>(),
      sl<KeyValueStorage>(),
      sl<TorrentEngine>(),
      sl<FavoritesCubit>(),
      sl<IdentityCubit>(),
      sl<CacheManager>(),
      sl<LiveStreamResolver>(),
      sl<ReactionHaptics>(),
      moby: sl<Moby>(),
    ),
  );
  sl.registerFactory<VoiceCubit>(() => VoiceCubit(sl<WatchRepository>(), sl<IdentityCubit>()));
  sl.registerFactory<CameraCubit>(() => CameraCubit(sl<WatchRepository>(), CameraVideoChannel()));
}
