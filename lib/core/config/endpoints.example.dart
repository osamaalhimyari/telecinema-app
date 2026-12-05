/// Template for `endpoints.dart` (which is git-ignored).
///
/// Copy this file to `endpoints.dart` in the same folder and fill in the real
/// values, then build. Keeping the actual endpoints out of version control
/// means the catalogue / torrent / subtitle providers aren't baked into the
/// public history.
class Endpoints {
  Endpoints._();

  /// apibay (The Pirate Bay JSON API) free-text search endpoint.
  static const String apibay = '';

  /// Cinemeta (Stremio metadata addon) base URL.
  static const String cinemeta = '';

  /// OpenSubtitles legacy REST API base URL.
  static const String openSubtitles = '';

  // TopCinema's mirrors are not configured here: the scrape runs on the
  // backend, which reads them from the admin-managed sources table
  // (`/admin/scrapers`).

  /// IMDb GraphQL API — the endpoint imdb.com itself calls, used on-device for
  /// season/episode ratings + still images. Public, no key: keep as-is.
  static const String imdbGraphql = 'https://api.graphql.imdb.com/';

  /// Public trackers appended to every built magnet to seed peer discovery.
  static const List<String> trackers = [
    // 'udp://tracker.example.org:1337/announce',
  ];

  /// Google sign-in — the **Web** OAuth client ID from Google Cloud Console
  /// (APIs & Services → Credentials). Passed as `serverClientId` so the ID
  /// token's audience is this client; the server must list it in its allowed
  /// client IDs (admin panel → Settings → Google sign-in). Required on Android.
  static const String googleServerClientId = '';

  /// Google sign-in — the **iOS** OAuth client ID. Also add its reversed form
  /// as a URL scheme in ios/Runner/Info.plist. Empty is fine for Android-only.
  static const String googleIosClientId = '';

  /// In-app browser proxy key — must equal BROWSE_PROXY_KEY in the server's
  /// .env. Empty hides nothing but shows "not configured" on the Browser page.
  static const String browseKey = '';
}
