import 'package:get_it/get_it.dart';

import '/core/network/api_client.dart';
import '../data/datasources/sources_remote_datasource.dart';

/// Link sources managed from Admin → Sources (scripts run on the server).
Future<void> injectSourcesSingletons(GetIt sl) async {
  sl.registerLazySingleton<SourcesRemoteDataSource>(
    () => SourcesRemoteDataSourceImpl(sl<ApiClient>()),
  );
}
