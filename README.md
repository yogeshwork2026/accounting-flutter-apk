# Plywood Accounts (Flutter)

A pure Flutter version of the React frontend (`account_frontend_round6`). It talks to the
existing backend through the same REST API. Round 3 needs the round 7 backend (`account_backend_round7.zip`, see its ROUND7_NOTES.md: one migration adds the second phone and the default godown). Everything else also works on round 6.

One codebase builds:
- **Android APK**
- **Windows desktop** (.exe)
- **Linux desktop**

## Build on your machine

```bash
flutter pub get
flutter build windows --release --dart-define=API=https://your-server:4000
flutter build apk     --release --dart-define=API=https://your-server:4000
flutter build linux   --release --dart-define=API=https://your-server:4000
```

`API` is the default server address. The client can change it any time on the login screen
("Server address") or from the user menu, without rebuilding.

Outputs:
- Windows: `build/windows/x64/runner/Release/` (zip the whole folder for the client)
- APK: `build/app/outputs/flutter-apk/app-release.apk`
- Linux: `build/linux/x64/release/bundle/`

## Build on GitHub (no Android SDK needed locally)

1. Push this folder to a GitHub repository.
2. Optional: set the repository variable `API_URL` (Settings → Secrets and variables → Actions → Variables).
3. Actions tab → "Build apps" → Run workflow (or push a tag like `v1.0.0`).
4. Download the APK / Windows / Linux artifacts from the run.

## Notes
- Release APKs are signed with the debug key until you add your own keystore
  (see https://docs.flutter.dev/deployment/android#signing-the-app). Fine for sideloading, needed for Play Store.
- Cleartext `http://` is allowed on Android so a LAN server like `http://192.168.1.10:4000` works.
- See `PORT_CHECKLIST.md` for which screens are ported and which are still pending.

## Phone vs desktop layout
- Screens narrower than 900 px (phones, small tablets) get the mobile layout: an app bar with back arrow and
  page title, bottom navigation, a + button for Create, bottom sheets, and tables shown as cards.
- Wider screens get the desktop layout from the React app (sidebar, top bar, tables). Create forms open inside
  the main area so the header and sidebar stay visible.
- For screenshots on Linux you can force a window size: `PLY_SIZE=400x860 ./plywood_accounts`.

## Voice typing on desktop (round 13)

Every input has a mic button on Windows and Linux too, the same as on the phone.

- **Windows:** uses the speech recogniser built into Windows (works offline). If Windows says it is not installed, add
  English speech in Settings › Time & language › Speech. Allow the microphone in Settings › Privacy › Microphone.
- **Linux (64-bit):** the first tap downloads the offline Vosk engine and an Indian-English model (about 45 MB) into
  `~/.local/share/plywood_accounts/voice`. Sound is recorded with `arecord` (alsa-utils), `parecord` or `pw-record`.
  For PCs without internet, copy `libvosk.so` into the bundle's `lib/` folder and an unzipped Vosk model into
  `data/vosk-model/`; those are used first.
