# TeleCinema

> Synchronized video rooms, a movie and series catalogue, live chat, reactions and voice: the Flutter app.

![Flutter](https://img.shields.io/badge/Flutter-3.11%2B-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-SDK%203.11-0175C2?logo=dart&logoColor=white)
![State](https://img.shields.io/badge/State-BLoC%2FCubit-8A2BE2)
![Realtime](https://img.shields.io/badge/Realtime-Socket.IO-010101?logo=socketdotio&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Android-success)

TeleCinema lets people watch the same video together, in sync, from anywhere. Playback is driven by an authoritative server clock, so everyone in a room sees the same moment — whether the video was uploaded directly, downloaded from a link, or embedded from a third-party site. Around the video sits a live social layer: chat, emoji reactions, presence, and burst push-to-talk voice.

The app is the companion to an [AdonisJS](https://adonisjs.com/) backend and speaks the **exact same realtime protocol as the web client**, so users on any platform share one room seamlessly.

---

## Table of Contents

- [Features](#features)
- [Architecture](#architecture)
- [Tech Stack](#tech-stack)
- [Project Structure](#project-structure)
- [Getting Started](#getting-started)
- [Configuration](#configuration)
- [Realtime Protocol](#realtime-protocol)
- [Localization & Theming](#localization--theming)
- [Supported Platforms](#supported-platforms)

---

## Features

### Rooms and playback

- **Synchronized playback**: the server is the single source of truth for the playhead. The client corrects small drift by nudging the playback rate and hard-seeks past a threshold. A slow viewer makes the room wait, then everyone resumes together.
- **Create a room from any source**: Torrent / magnet, Download link, Stream (direct mp4 or m3u8 link), YouTube, Telegram post, Upload a file, or **Play locally** from a file on the device. The link is optional: an empty room gets its video later with **Add video**.
- **Google Drive** share links are accepted as they are and turned into the direct file link.
- **Several videos in one room**: the playing video's name shows beside the room name; tap it to open the list and jump to another. Add by file, by link, or with **Get it from the show page**. Rename and delete videos, or delete the video only and keep the room.
- **Bookmarks per video**, shown as `20:04 · name`.
- **Player**: libmpv-based (`media_kit`), fullscreen, picture in picture, playback speed, volume, touch lock, resync.
- **Subtitles**: add an `.srt` / `.vtt` file or search and download one; adjust timing, size and thickness.
- **Offline**: download a room's video to the device, pause and resume, and manage cached videos and transfers.
- **Host tools**: host-only playback, ready check, schedule a watch time with "Coming / Later", room password, move the room to another group.
- **Share**: invite link, QR code, and "share a copy" to give another group its own copy of the room.

### Social

- Live chat with typing indicator and retry for unsent messages.
- Emoji reactions (8 per room) and reaction replay.
- Voice messages, push-to-talk, voice call and video.
- Raise hand, draw, soundboard, quick messages.
- Viewer list and live viewer count.

### Catalogue

- Browse and search movies and series, with genres and sorting; title pages with seasons and episodes.
- **Use** on a title opens the create-room screen for it.
- **Choose a source**: one button lists the link sources the server offers (direct download sites and torrents). Links show the quality, the size (`3.4 GB`) and, for torrents, the seeders.
- Favorites, recent releases, and **release alerts** for favorited titles, with a bell list and a per-title switch.
- YouTube search and Live TV channels.

### In-app browser

- Browse a site, list the links on the page, and create a room from a link.
- Saved sites.
- Ad blocking: requests and links to a bundled list of ad hosts are dropped.

### Groups and account

- Sign in with Google.
- Groups: create, join by invite code or link, public groups, members, mute notifications.
- Push notifications (Firebase): watch invites, scheduled-room reminders and release alerts, with pictures.
- English / Arabic with full RTL; Arabic is drawn in the **Cairo** font. Light / dark theme. Language and theme are saved on the account.
- In-app update: the app downloads and installs a new APK published from the server's admin.

---

## Architecture

The codebase follows **Clean Architecture** with a **feature-first** layout. Each feature is split into three layers:

```
presentation  →  domain  →  data
   (BLoC)        (entities,    (datasources,
                  use cases,    models,
                  repos)        repo impls)
```

- **Domain** holds framework-agnostic entities, repository contracts, and use cases.
- **Data** implements those contracts against the REST API and the Socket.IO layer, mapping DTOs to entities.
- **Presentation** uses Cubits/BLoCs for state and `go_router` for navigation.

Cross-cutting concerns (the shared socket, identity, theme, locale, storage, networking) live under `core/` and `logic/`. Errors are modeled functionally: data sources throw typed exceptions, repositories convert them into `Failure`s, and use cases return `Either<Failure, T>` (via `dartz`), so the UI handles success and failure explicitly without try/catch sprawl.

A **single shared socket** is kept alive per signed-in user; each room binds its own typed event streams onto it and tears them down on leave.

---

## Tech Stack

| Concern | Package(s) |
| --- | --- |
| State management | `bloc`, `flutter_bloc`, `hydrated_bloc` (persisted state) |
| Dependency injection | `get_it` |
| Functional core | `dartz`, `equatable` |
| Routing | `go_router` |
| Networking (REST) | `dio`, `http` |
| Realtime | `socket_io_client` (Socket.IO v4 protocol) |
| Media | `media_kit` (libmpv), `webview_flutter`, `flutter_svg`, `cached_network_image`, `simple_pip_mode` |
| Pickers | `image_picker`, `file_picker` |
| Voice | `record`, `just_audio`, `flutter_pcm_sound`, `audio_session` |
| Torrents | Rust library through `flutter_rust_bridge` |
| Sign-in and push | `google_sign_in`, `firebase_core`, `firebase_messaging`, `flutter_secure_storage` |
| Sharing | `share_plus`, `qr_flutter` |
| Storage / platform | `shared_preferences`, `path_provider`, `package_info_plus`, `open_filex`, `permission_handler`, `flutter_foreground_task` |
| Localization | `flutter_localizations` |

---

## Project Structure

```
lib/
├── main.dart                 # Bootstraps DI, hydrated storage, MaterialApp.router
├── core/                     # Cross-cutting building blocks
│   ├── config/               # AppConfig — base URL + derived REST/media/socket URLs
│   ├── constants/            # Tunables (sync thresholds, chat limits, debounce)
│   ├── network/              # Dio API client + typed responses
│   ├── errors/               # Exceptions, Failures, message mapping
│   ├── localization/         # AppLocalizations + en/ar string tables
│   ├── theme/                # Colors and light/dark themes
│   └── services/             # Theme & locale read-only service interfaces
├── logic/                    # App-wide stateful logic
│   ├── socket/               # Shared SocketCubit + connection handlers
│   ├── auth/                 # Signed-in session
│   ├── identity/             # Display name
│   ├── favorites/ preferences/   # Favorites and account preferences
│   ├── theme/                # ThemeCubit (persisted)
│   ├── localization/         # LocaleCubit (persisted, RTL-aware)
│   └── storage/              # Key-value storage abstraction
├── features/                 # One folder per feature (data / domain / presentation)
│   ├── auth/                 # Google sign-in, splash
│   ├── rooms/                # Room list, create, copy
│   ├── watch/                # In-room experience: sync, chat, reactions, voice, bookmarks
│   ├── groups/               # Groups, invites, public groups
│   ├── browse/ cinema/ imdb/ discover/   # Catalogue and title pages
│   ├── sources/ topcinema/   # Link sources and their pickers
│   ├── favorites/ releases/  # Favorites and release alerts
│   ├── web_browser/          # In-app browser and ad block
│   ├── subtitles/ cache/ operations/     # Subtitles, offline videos, transfers
│   ├── memes/ emojis/ quick_messages/    # Soundboard, reactions, quick messages
│   ├── tv/                   # Live TV
│   ├── push/ app_update/     # Notifications and in-app update
│   └── shell/                # Bottom navigation
├── injections/               # Composition root (singletons + factories)
└── routes/                   # go_router configuration
```

---

## Getting Started

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) **3.11+** (Dart SDK `^3.11.0`)
- A running instance of the TeleCinema **AdonisJS backend** (serves the REST API, Socket.IO endpoint, and static video/thumbnail/subtitle assets)
- Android Studio (Android SDK) for the Android build

### Installation

```bash
# 1. Fetch dependencies
flutter pub get

# 2. Point the app at your backend (see Configuration below)
#    edit lib/core/config/app_config.dart

# 3. Run on a connected device, emulator, or browser
flutter run
```

### Build

```bash
flutter build apk --release
```

---

## Configuration

The server address has a built-in default in [lib/core/config/app_config.dart](lib/core/config/app_config.dart) and can be changed in the app under **Settings → Server**. The REST API (`/api`), the Socket.IO endpoint and the media URLs are all derived from it.

| Target | Server address |
| --- | --- |
| Deployed server | `https://your-domain.com` |
| Android emulator | `http://10.0.2.2:3333` (host machine's localhost) |
| Physical device | `http://192.168.x.x:3333` (your PC's LAN IP) |

Google sign-in and push need your own Firebase files, which are not in the repo:

- `android/app/google-services.json`
- `ios/Runner/GoogleService-Info.plist`

---

## Realtime Protocol

The watch experience runs over Socket.IO, using the same event set as the web client. The client binds these once per room and emits commands as the user interacts.

**Client → server:** `join_room` / `leave_room`, `control` (play / pause / seek / rate), `buffer_state`, `force_resync`, `change_source`, `chat`, `typing`, `reaction`, `raise_hand`, `meme_play`, `ready_start` / `ready_answer` / `ready_cancel` / `ready_force`, `voice_start` / `voice_chunk` / `voice_end` / `voice_read`, `live_start` / `live_frame` / `live_end`.

**Server → client:** the matching room events, including `sync`, `wait_state`, `chat`, `viewer_count`, `room_users`, `source_changed`, `subtitle_changed`, `reaction` and `room_deleted`.

Rooms, episodes, groups, favorites, sources, release alerts and push registration go over the REST API under `/api`.

---

## Localization & Theming

- **Languages:** English (`en`) and Arabic (`ar`), with full **right-to-left** layout support when Arabic is active.
- **Font:** Arabic text uses the bundled **Cairo** font.
- **Persistence:** The locale and the theme are stored locally and on the account, and restored on the next launch or sign-in.
- Translations live in [lib/core/localization/lang/](lib/core/localization/lang/); access them in widgets through the `context.tr` extension.

---

## Supported Platforms

| Platform | State |
| --- | --- |
| Android | Built and released (APK, with in-app update). |
| iOS, Windows, macOS, Linux | Project folders are present; not built or tested for release. |
| Web | Does not build at the moment (native plugins). The website in the server repo covers the browser. |

---

<p align="center"><sub>Built with Flutter · Clean Architecture · BLoC</sub></p>
