import 'package:get_it/get_it.dart';

import '../data/firebase_ai_text_client.dart';
import '../domain/moby.dart';

/// Registers Moby (the assistant behind the long search and `@moby` in chat).
Future<void> injectAiSingletons(GetIt sl) async {
  sl.registerLazySingleton<AiTextClient>(() => FirebaseAiTextClient());
  sl.registerLazySingleton<Moby>(() => Moby(sl<AiTextClient>()));
}
