class RoutesNames {
  RoutesNames._();

  /// Downloads from YouTube, Instagram, TikTok… (`/downloads?url=`).
  static const downloads = 'downloads';

  /// Startup splash while the stored session is checked.
  static const splash = 'splash';

  /// Google sign-in page (signed-out users only).
  static const login = 'login';

  /// Home — the signed-in user's groups (first bottom-nav tab).
  static const groups = 'groups';

  /// One group: members, its rooms and its favorites (`/group/:id`).
  static const group = 'group';

  /// Invite link handler (`/join/:code`).
  static const joinGroup = 'join-group';

  /// Public groups anyone can join (`/groups/public`).
  static const publicGroups = 'public-groups';

  /// Copy-room share link handler (`/r/:token`).
  static const copyRoom = 'copy-room';

  /// Recently released movies and series (Cinemeta), newest first.
  static const recentReleases = 'recent-releases';

  /// Cinema catalogue (EgyBest) — its own bottom-nav tab, beside Browse.
  static const cinema = 'cinema';

  /// A title's detail page in the Cinema catalogue.
  static const cinemaDetail = 'cinema-detail';

  /// Browse catalogue (second bottom-nav tab).
  static const browse = 'browse';

  /// In-app browser that loads sites through the server's IP.
  static const webBrowser = 'web-browser';

  /// Saved movies/series (third bottom-nav tab).
  static const favorites = 'favorites';

  /// Live TV catalogue (YacineTV) — its own bottom-nav tab.
  static const tv = 'tv';

  /// YouTube search → server-download room creation (fourth bottom-nav tab).
  static const youtube = 'youtube';

  /// A title's detail page in the Browse catalogue.
  static const browseDetail = 'browse-detail';

  /// Create-room form.
  static const createRoom = 'create-room';

  /// The synchronized player for a single room. Carries the slug as a path
  /// param so deep links survive a cold start.
  static const room = 'room';

  /// In-room "Download subtitle" search (OpenSubtitles), pushed above the room.
  static const subtitles = 'subtitles';

  /// Library of videos cached on this device (download-for-offline manager).
  static const cached = 'cached';

  /// New episodes / movie releases of my groups' favorites (the bell).
  static const releases = 'releases';
}
