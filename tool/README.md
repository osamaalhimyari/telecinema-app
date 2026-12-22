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
