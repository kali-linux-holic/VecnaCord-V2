# VecnaCord

Discord client for **Android (.apk)** and **Windows (.exe)**.

- **Android:** native phone-style UI — bottom tabs for **Servers / Messages / You**, native server list, channel list, DM list and chat. Messages are read and sent through Discord's real API, so they sync with your account instantly.
- **Android voice / advanced features:** tap a voice channel or **Open full Discord** to use the real Discord web client inside the app (reactions, replies, threads, voice). The **Vecna Loud** panel is injected there too.
- **Windows:** full real Discord web app inside a native WebView — exact desktop Discord UI and real actions.
- Token login: paste your Discord user token once.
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
- **Windows installer:** `VecnaCord-Setup.exe` (recommended — installs into the folder where you place the setup file; run it again to uninstall and reinstall cleanly)
- **Windows portable:** `VecnaCord-Windows-Portable.zip` (extract and run; contains the exe + all DLLs + data)
- **Windows:** `VecnaCord-Windows.exe` (bare exe; it will NOT run alone, use the installer or portable zip)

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
cp -R ../deploy/android/res/. android/app/src/main/res/
flutter pub get
flutter build apk --release
```

```powershell
# Windows
cd app
flutter create --platforms=windows --org com.vecna --project-name vecnacord "$env:TEMP\vecna_windows"
Copy-Item -Recurse "$env:TEMP\vecna_windows\windows" .\windows
Copy-Item ..\deploy\windows\app_icon.ico .\windows\runner\resources\app_icon.ico -Force
flutter pub get
flutter build windows --release
```

## How to get your Discord token (PC)

1. Open <https://discord.com/app> in Chrome/Edge and log in.
2. Press `Ctrl + Shift + I` to open Developer Tools.
3. Open the **Console** tab.
4. Run:

   ```js
   localStorage.getItem("token")
   ```

5. Copy the value (without the surrounding quotes) and paste it into VecnaCord.

If `localStorage` is undefined in the Console, use a trusted **Discord Token Login** browser extension or get the token from a PC where the Console method works. Never paste your token into a random website or share it with anyone.

## How token login works

At document start, the app writes the token into Discord's `localStorage` using the same `token` key the web client uses, then Discord loads `/channels/@me`. The token is stored on-device through `flutter_secure_storage`: Android Keystore-backed encryption on Android, and a DPAPI-encrypted file on Windows.

If Discord shows the login page after a token login attempt, the token is invalid or expired. Open the loud panel → **Logout**, then paste a fresh token.

## Logout behavior

Logging out from VecnaCord is **local only**. Use the **You → Logout** button in the Android app, the **Logout** button in the Vecna Loud panel, or Discord's own **Log Out** button inside the app — all are routed to VecnaCord's safe logout:

- Only VecnaCord's saved token and WebView session are cleared.
- Discord's `/auth/logout` API is **not** called, so your original account stays logged in on the official Discord app/website.
- After logout you are taken back to the token entry screen.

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
    app.dart             token gate / Android-native vs Windows-web switch
    theme.dart           Discord-like dark theme + brand colors
    services/
      token_store.dart   secure token storage
      discord_api.dart   Discord REST client (guilds, DMs, messages)
      discord_helpers.dart  token sanitization, avatars, DM sort, time format
      injection.dart     token injection + WebAudio loud panel JS
    ui/
      vecna_logo.dart    geometric VecnaCord logo mark
      token_gate.dart    token entry screen
      discord_web_view.dart  shared WebView host + mic permission + logout guard
      discord_shell.dart Windows WebView shell
      phone/             Android native phone-style UI
        phone_shell.dart bottom tabs + startup data
        phone_widgets.dart  avatars, guild icons, empty state
        servers_screen.dart
        dms_screen.dart
        channels_screen.dart
        chat_screen.dart
        you_screen.dart
        discord_web_screen.dart  per-channel real Discord web + loud panel
  test/                  unit & widget tests
deploy/
  android/               Android manifest + adaptive/legacy app icons
  windows/               Windows app_icon.ico
.github/workflows/       CI build for APK + EXE
```

## Notes

- Windows build needs WebView2 Runtime. It is preinstalled on Windows 10/11; if missing, install the Evergreen WebView2 Runtime from Microsoft.
- On Windows, allow microphone access for desktop apps: **Settings → Privacy & security → Microphone → Let desktop apps access your microphone**.
- The Windows exe is unsigned, so SmartScreen may warn. Builds from GitHub Actions are reproducible from this source.
- Android release APKs are signed with the CI debug keystore. Uninstall the old app before installing a new build if Android complains about signatures.
- Android native chat refreshes every ~4 seconds through Discord's REST API. For reactions, replies, threads, attachments upload, and voice, use **Open in Discord** / **Open full Discord** — that opens the real Discord web client with the same token.
- This project does not include a Discord bot, server, database, or admin panel. Everything runs locally through Discord's own API/web client.
