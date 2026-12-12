import 'package:get_it/get_it.dart';

import '/core/network/api_client.dart';
import '/logic/storage/key_value_storage.dart';
import 'data/releases_remote_datasource.dart';
import 'presentation/bloc/releases_cubit.dart';

/// Release alerts (new episodes / movie releases of my groups' favorites).
Future<void> injectReleasesSingletons(GetIt sl) async {
  sl.registerLazySingleton<ReleasesRemoteDataSource>(() => ReleasesRemoteDataSource(sl<ApiClient>()));
  sl.registerLazySingleton<ReleasesCubit>(() => ReleasesCubit(sl<ReleasesRemoteDataSource>(), sl<KeyValueStorage>()));
}
