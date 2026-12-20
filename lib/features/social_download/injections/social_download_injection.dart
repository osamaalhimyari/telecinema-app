import 'package:get_it/get_it.dart';

import '../data/social_dl_channel.dart';
import '../presentation/bloc/social_downloads_cubit.dart';

/// Downloads page (YouTube, Instagram, TikTok… through yt-dlp on the phone).
Future<void> injectSocialDownloadSingletons(GetIt sl) async {
  sl.registerLazySingleton<SocialDlChannel>(SocialDlChannel.new);
  sl.registerLazySingleton<SocialDownloadsCubit>(
    () => SocialDownloadsCubit(sl<SocialDlChannel>()),
  );
}
