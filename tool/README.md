# tool/

## release.ps1 — build, upload, raise the version

One command for a release: raises the version in `pubspec.yaml`, builds the
three per-CPU APKs, and uploads them as **one version** to the server's admin
page (Admin → versions).

Run it from Windows PowerShell (5.1 or newer), from the app folder:

```powershell
$env:TELECINEMA_ADMIN_EMAIL = 'admin@example.com'
$env:TELECINEMA_ADMIN_PASSWORD = '...'
.\tool\release.ps1 -Server https://your-server -Notes "What is new"
```

If scripts are blocked: `powershell -ExecutionPolicy Bypass -File tool\release.ps1 ...`

### Parameters

| Parameter | Meaning |
| --- | --- |
| `-Bump patch\|minor\|build\|none` | What to raise before building. Default `build` (`1.0.5+26` → `1.0.5+27`). `patch` → `1.0.6+27`, `minor` → `1.1.0+27`. The build number goes up with every bump. |
| `-Server <url>` | Base address of the server. **Required for the upload, no default.** |
| `-AdminEmail`, `-AdminPassword` | Admin dashboard login. Default: the environment variables `TELECINEMA_ADMIN_EMAIL` / `TELECINEMA_ADMIN_PASSWORD`. Never saved anywhere. |
| `-Notes <text>` | Release notes shown to users. |
| `-SkipUpload` | Bump and build only. |
| `-SkipBuild` | Upload the APKs already in `build\app\outputs\flutter-apk` (no bump). |
| `-DryRun` | Print what would happen. Changes nothing, builds nothing, sends nothing. |

### What it does

1. Reads `version: X.Y.Z+N` from `pubspec.yaml` and writes the bumped one.
2. Runs `flutter build apk --release --split-per-abi`.
3. Checks the three APKs exist (`arm64-v8a`, `armeabi-v7a`, `x86_64`) and prints their sizes.
4. Signs in at `/admin/login` and posts the three files to `/admin/versions`,
   the same way the upload page does. The server reads the version from the
   APKs themselves.

### Good to know

- An upload is **published at once**: every connected app is told to check for
  the update. There is no draft step.
- If the build fails (or an APK is missing), `pubspec.yaml` is put back exactly
  as it was and the script exits with code 1.
- If the build succeeds but the upload fails, the new version stays in
  `pubspec.yaml` (it matches the APKs that were built). Fix the problem and run
  `.\tool\release.ps1 -SkipBuild -Server ...` to upload the same APKs.
- The server refuses a version that is already uploaded (same name and build
  number).
- The script does not set "Force update"; tick it on the version's edit page
  in the admin when needed.
- The script does not commit. Commit `pubspec.yaml` after a release.
- Any failure exits with code 1.

## gen_icon.dart

Generates the launcher icon sources (see the note in `pubspec.yaml`).

## Test setup — a signed-in app on a local server

Lets you test the screens behind the Google login on an emulator, without
touching the real server or its database.

1. Start the local test server, from the `watch-party` folder (Git Bash or PowerShell):

   ```
   node --import=@poppinss/ts-exec bin/e2e_server.ts
   ```

   It always uses its own database file `tmp/e2e.sqlite3` and port 3344
   (change with `E2E_PORT`), and refuses to start on anything else. It creates
   the user `tester@test.local` and a group "Test group", then prints a line
   `[e2e] TOKEN=...` (valid 30 days).

2. Build a debug APK that signs in with that token, from the app folder:

   ```
   flutter build apk --debug --target-platform android-x64 --dart-define=TC_TEST_SERVER=http://10.0.2.2:3344 --dart-define=TC_TEST_TOKEN=<the token>
   ```

   `10.0.2.2` is how an emulator reaches this computer. Install
   `build\app\outputs\flutter-apk\app-debug.apk` on a test emulator (a debug
   build cannot be installed over the release app; use an emulator that does
   not have it).

The two `TC_TEST_*` values only work in debug builds; release builds ignore them.

Server tests (117+, on their own `tmp/test.sqlite3`): `node ace test` in `watch-party`, see `tests/README.md` there.
