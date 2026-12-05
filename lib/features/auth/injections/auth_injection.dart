import 'package:get_it/get_it.dart';

import '/core/network/api_client.dart';
import '/logic/auth/auth_cubit.dart';
import '../data/datasources/auth_remote_datasource.dart';
import '../data/datasources/auth_token_store.dart';
import '../data/datasources/google_auth_datasource.dart';
import '../data/repositories/auth_repository_impl.dart';
import '../domain/repositories/auth_repository.dart';

Future<void> injectAuthSingletons(GetIt sl) async {
  sl.registerLazySingleton<AuthRepository>(
    () => AuthRepositoryImpl(
      AuthRemoteDataSourceImpl(sl<ApiClient>()),
      GoogleAuthDataSource(),
      AuthTokenStore(),
    ),
  );
  sl.registerSingleton<AuthCubit>(AuthCubit(sl<AuthRepository>()));
}
