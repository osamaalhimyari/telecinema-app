import 'package:get_it/get_it.dart';

import '/core/network/api_client.dart';
import '../data/datasources/groups_remote_datasource.dart';
import '../presentation/bloc/groups_cubit.dart';
import '../presentation/bloc/public_groups_cubit.dart';

/// The groups list is app-wide (a singleton provided in `main.dart`): the
/// Groups tab, Create Room, favorites and the room menu all read it.
Future<void> injectGroupsSingletons(GetIt sl) async {
  sl.registerLazySingleton<GroupsRemoteDataSource>(
    () => GroupsRemoteDataSourceImpl(sl<ApiClient>()),
  );
  sl.registerSingleton<GroupsCubit>(GroupsCubit(sl<GroupsRemoteDataSource>()));
}

/// Page-scoped BLoCs — fresh each time the page opens.
Future<void> injectGroupsFactories(GetIt sl) async {
  sl.registerFactory<PublicGroupsCubit>(() => PublicGroupsCubit(sl<GroupsCubit>()));
}
