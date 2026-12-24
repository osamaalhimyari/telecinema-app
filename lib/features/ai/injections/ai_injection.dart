import 'package:get_it/get_it.dart';

import '/core/network/api_client.dart';
import '/logic/storage/key_value_storage.dart';
import '../data/firebase_ai_text_client.dart';
import '../data/mlkit_on_device_ai.dart';
import '../data/moby_taste.dart';
import '../domain/moby.dart';
import '../domain/moby_cache.dart';
import '../domain/on_device_ai.dart';
import '../presentation/moby_context.dart';
import '../presentation/moby_screen.dart';

/// Registers Moby (the assistant behind the long search and `@moby` in chat).
Future<void> injectAiSingletons(GetIt sl) async {
  sl.registerLazySingleton<AiTextClient>(() => FirebaseAiTextClient());
  sl.registerLazySingleton<MobyScreen>(() => MobyScreen());
  sl.registerLazySingleton<MobyTaste>(() => MobyTaste(sl<ApiClient>(), sl<KeyValueStorage>()));
  sl.registerLazySingleton<OnDeviceAi>(() => MlKitOnDeviceAi(sl<KeyValueStorage>()));
  sl.registerLazySingleton<Moby>(
    () => Moby(
      sl<AiTextClient>(),
      cache: MobyCache(sl<KeyValueStorage>()),
      profile: mobyProfile,
      onDevice: sl<OnDeviceAi>(),
    ),
  );
}
