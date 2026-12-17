import 'package:get_it/get_it.dart';

import '/core/network/api_client.dart';
import '/logic/storage/key_value_storage.dart';
import '/logic/storage/shared_prefs_storage.dart';
import '../data/datasources/topcinema_remote_datasource.dart';
import '../data/topcinema_next_episode.dart';
import '../data/topcinema_scraper.dart';

/// Registers the ISOLATED topcinema "second way". Discovery runs on-device via
/// [TopcinemaScraper]; the mirror list and the final link resolution come from
/// the backend (see [TopcinemaRemoteDataSource] for why each half sits where it
/// does). No cubit/factory — the picker drives the data source.
Future<void> injectTopcinemaSingletons(GetIt sl) async {
  sl.registerLazySingleton<TopcinemaScraper>(() => TopcinemaScraper());
  sl.registerLazySingleton<TopcinemaRemoteDataSource>(
    () => TopcinemaRemoteDataSourceImpl(
      sl<TopcinemaScraper>(),
      sl<ApiClient>(),
      serverFirst: () =>
          sl<KeyValueStorage>().getBool(StorageKeys.directSearchOnServer) ??
          StorageKeys.directSearchOnServerDefault,
    ),
  );
  sl.registerLazySingleton<TopcinemaNextEpisode>(
    () => TopcinemaNextEpisode(sl<TopcinemaRemoteDataSource>(), sl<KeyValueStorage>()),
  );
}
