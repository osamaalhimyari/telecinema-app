import '/core/config/endpoints.dart';

/// Central configuration for the watch-party client.
///
/// The app talks to the AdonisJS backend two ways:
///   * a JSON REST API under `/api` (room catalogue + lifecycle), and
///   * the Socket.IO endpoint at the server root (realtime sync, chat,
///     presence, reactions, voice) — the *same* protocol the web client uses.
///
/// Both live on the same origin, so a single [baseUrl] drives everything.
class AppConfig {
  AppConfig._();

  // ===========================================================================
  // ⚠️  SET THIS to your deployed watch-party server (the AdonisJS app).
  //
  //   * Deployed server : 'https://your-domain.com'
  //   * Android emulator: 'http://10.0.2.2:3333'   (host machine's localhost)
  //   * Physical device : 'http://192.168.x.x:3333' (the PC's LAN IP)
  //
  // The repo is named "telecinema"; replace the placeholder below with the
  // real public URL. HTTP (not HTTPS) is permitted on Android/iOS via the
  // cleartext flags already set in the native manifests.
  // ===========================================================================
  /// The built-in server, used when the user hasn't overridden it. The "Reset
  /// to default" button in Settings restores this.
  static const String defaultBaseUrl = Endpoints.defaultBaseUrl;

  /// The active server origin. Mutable so it can be overridden at runtime from
  /// Settings (persisted, then loaded at startup before the network layer is
  /// built). Everything below — REST, Socket.IO, media URLs — derives from it.
  static String baseUrl = defaultBaseUrl;

  /// Strips surrounding whitespace and any trailing slashes so the derived
  /// `$baseUrl/api`, `$baseUrl/video/...` joins stay clean.
  static String normalizeUrl(String raw) {
    var v = raw.trim();
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    return v;
  }

  /// A usable server origin must be an absolute http(s) URL with a host.
  static bool isValidUrl(String raw) {
    final uri = Uri.tryParse(normalizeUrl(raw));
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  /// REST API root. Matches the `/api` prefix registered in `start/routes.ts`.
  static String get baseApiUrl => '$baseUrl/api';

  /// Socket.IO connects to the server root (default namespace, `/socket.io`).
  static String get socketBaseUrl => baseUrl;

  /// Absolute URL of a room's streamable video (`GET /video/:filename`, with
  /// HTTP range support). Empty filename → null (e.g. external rooms).
  static String? videoUrl(String? filename) =>
      (filename == null || filename.isEmpty)
      ? null
      : '$baseUrl/video/$filename';

  /// Absolute URL that streams a torrent room's video from the swarm
  /// (`GET /stream/:slug`, with HTTP range support). The server adds the
  /// magnet on demand, so the app never sees the magnet itself.
  static String? torrentStreamUrl(String? slug) =>
      (slug == null || slug.isEmpty) ? null : '$baseUrl/stream/$slug';

  /// Absolute URL that streams a youtube room (`GET /youtube/:slug`, range
  /// support). The server resolves the watch URL to a direct googlevideo stream
  /// and proxies it, so the app plays it like any file room.
  static String? youtubeStreamUrl(String? slug) =>
      (slug == null || slug.isEmpty) ? null : '$baseUrl/youtube/$slug';

  /// Absolute URL of a file room's adaptive-HLS master playlist
  /// (`GET /hls/:slug/master.m3u8`). media_kit/libmpv plays it and adapts across
  /// the server's bitrate ladder automatically ("Auto" quality). Additive to
  /// [videoUrl]: the progressive `/video/:filename` route remains the fallback,
  /// so older app builds (which don't request this) keep working unchanged.
  static String? hlsUrl(String? slug) =>
      (slug == null || slug.isEmpty) ? null : '$baseUrl/hls/$slug/master.m3u8';

  /// Absolute URL of a single HLS variant playlist — used to pin one quality.
  /// The server names variants `v0`, `v1`, … highest → lowest, so index 0 is the
  /// top rung. (`GET /hls/:slug/v:index/playlist.m3u8`.)
  static String? hlsVariantUrl(String? slug, int index) =>
      (slug == null || slug.isEmpty)
      ? null
      : '$baseUrl/hls/$slug/v$index/playlist.m3u8';

  /// Absolute URL of a live-TV room's HLS relay (`GET /livetv/:slug`). The
  /// server fetches the (ISP-blocked, header-gated) channel stream and rewrites
  /// it through itself, so the device plays it like any other HLS source — no
  /// per-channel headers needed client-side.
  static String? liveStreamUrl(String? slug) =>
      (slug == null || slug.isEmpty) ? null : '$baseUrl/livetv/$slug';

  /// Absolute URL of a room's thumbnail (served statically from `public/`).
  static String? thumbnailUrl(String? filename) =>
      (filename == null || filename.isEmpty)
      ? null
      : '$baseUrl/thumbnails/$filename';

  /// Absolute URL of a room's subtitle track (`GET /subtitles/:filename`).
  static String? subtitleUrl(String? filename) =>
      (filename == null || filename.isEmpty)
      ? null
      : '$baseUrl/subtitles/$filename';

  /// Absolute URL of a chat voice message (served statically from
  /// `public/voice/`). The chat message carries just the filename.
  static String? voiceUrl(String? filename) =>
      (filename == null || filename.isEmpty)
      ? null
      : '$baseUrl/voice/$filename';

  /// Absolute URL of a soundboard clip. The library hands out a *relative*
  /// `downloadPath` (`/api/memes/:id/download`) precisely so it can be joined
  /// onto whatever origin is configured here — a user-overridden server keeps
  /// fetching its own clips.
  static String memeUrl(String downloadPath) =>
      downloadPath.startsWith('http') ? downloadPath : '$baseUrl$downloadPath';

  /// Shareable deep link to a room (`/room/:slug`), matching the go_router
  /// route. Used by the in-room Share action.
  static String roomUrl(String slug) => '$baseUrl/room/$slug';
}
