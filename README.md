# VecnaCord

Discord client for **Android (.apk)** and **Windows (.exe)** that runs the real Discord web app inside a native WebView.

- Token login: paste your Discord user token once.
- Real Discord UI and real actions: servers, channels, DMs, messages, reactions, voice — everything is the actual Discord web client.
- Built-in **Vecna Loud** panel: opens when you join a voice channel.
  - Mic boost (50% → 400%)
  - Bass shelf
  - Compressor
  - Safety limiter
  - Incoming voice loudness boost
  - Preset buttons: Normal / Loud / Max
  - Optional mic monitor (headphones only)

> **Warning:** This is a third-party client that uses a user token, not a bot token. Use only your own account. Never share your token. Discord can change the web client or token storage at any time, which may break token login.

## Download / Build

The repo builds both artifacts with GitHub Actions.

- **Android:** `VecnaCord-Android.apk`
- **Windows:** `VecnaCord-Windows-Portable.zip` (recommended — contains the exe + all DLLs + data)
- **Windows:** `VecnaCord-Windows.exe` (bare exe; it will NOT run alone, use the zip)

### Build manually

Requirements:

- Flutter 3.27+ stable
- Android SDK + Java 17
- Visual Studio 2022 with Desktop C++ and ATL (Windows build)
- NuGet CLI on PATH (Windows build)

```bash
# Android
cd app
flutter create --platforms=android --org com.vecna --project-name vecnacord /tmp/vecna_android
cp -R /tmp/vecna_android/android ./android
cp ../deploy/android/AndroidManifest.xml android/app/src/main/AndroidManifest.xml
flutter pub get
flutter build apk --release
```

```powershell
# Windows
cd app
flutter create --platforms=windows --org com.vecna --project-name vecnacord "$env:TEMP\vecna_windows"
Copy-Item -Recurse "$env:TEMP\vecna_windows\windows" .\windows
flutter pub get
flutter build windows --release
```

## How token login works

At document start, the app writes the token into Discord's `localStorage` using the same `token` key the web client uses, then Discord loads `/channels/@me`. The token is stored on-device in Android Keystore / Windows Credential Manager through `flutter_secure_storage`.

If Discord shows the login page after a token login attempt, the token is invalid or expired. Open the loud panel → **Logout**, then paste a fresh token.

## How the loudness panel works

The app overrides `navigator.mediaDevices.getUserMedia` inside Discord and routes the microphone stream through WebAudio:

```
mic -> highpass -> bass shelf -> gain -> compressor -> limiter -> Discord
```

Because Discord receives the processed stream, the boost is actually sent to the voice channel. Incoming `<audio>` elements are routed through a WebAudio gain node so the voice loudness slider can go above 100%.

Presets:

| Preset | Mic | Bass | Voice | Compressor |
|---|---:|---:|---:|---|
| Normal | 100% | 0 dB | 100% | off |
| Loud | 250% | +4 dB | 175% | on |
| Max | 400% | +10 dB | 300% | on |

The settings are saved in Discord's `localStorage` under `vecna_loud_settings`.

## Project layout

```
app/                     Flutter app
  lib/
    app.dart             token gate / shell switch
    theme.dart           Discord-like dark theme
    services/
      token_store.dart   secure token storage
      injection.dart     token injection + WebAudio loud panel JS
    ui/
      token_gate.dart    token entry screen
      discord_shell.dart WebView host + mic permission
deploy/android/          Android manifest with mic/internet permissions
.github/workflows/       CI build for APK + EXE
```

## Notes

- Windows build needs WebView2 Runtime. It is preinstalled on Windows 10/11; if missing, install the Evergreen WebView2 Runtime from Microsoft.
- The Windows exe is unsigned, so SmartScreen may warn. Builds from GitHub Actions are reproducible from this source.
- Android release APKs are signed with the CI debug keystore. Uninstall the old app before installing a new build if Android complains about signatures.
- This project does not include a Discord bot, server, database, or admin panel. Everything runs locally through Discord's own web client.
