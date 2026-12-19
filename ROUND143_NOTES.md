# Round 143 – SmartVyapari name and icon

App version 1.0.145 (build 147). **App only** – the backend is not changed (round 140's backend stays).
Round 143 includes rounds 136 to 142.

## Deploy
1. Backend: nothing to do (keep `account_backend_round140.zip`).
2. Windows / Linux: build from `plywood_flutter_round143.zip` as before (`flutter build windows --release`).
   APK from the same zip (`flutter build apk --release`).
3. Checks: `flutter test test/round143_test.dart` (2 tests).

## 1. New name: SmartVyapari
- Phone: the name under the icon is now **SmartVyapari** (was "Accounting").
- Desktop: the window title, the Windows file details (Product name / Description) and the Linux title bar say SmartVyapari.
- Inside the app: the sign-in page and the side menu show SmartVyapari (under the company name, where it said
  "Accounting Suite"); the AI Assistant greets with "Welcome to SmartVyapari AI Assistant!"; desktop notifications
  come from SmartVyapari.
- Printed bills, statements and ledgers still show YOUR company name, as before.

## 2. New icon: book with S V
- The purple book with S and V and the green AI sparkle (files in `branding/v5/`).
- Android: launcher icon (square, round and the new adaptive icon on a purple background), a monochrome version for
  themed icons (Android 13+), and the logo on the start-up (splash) screen.
- Windows: `windows/runner/resources/app_icon.ico` (16 to 256 px) – the .exe, taskbar and window icon.
- In the app: the small logo on the sign-in page and in the side menu / Super Admin is now the SmartVyapari icon
  (was a plain box icon).
- Not changed: the package id (`in.accountingproject.accounting`) and the .exe file name (`plywood_accounts.exe`), so
  the new version installs over the old one and keeps its settings.

## Checks
- `flutter analyze`: no errors.
- `flutter test`: 430 pass. The only failure is the old round 66 "desktop Day Book layout" test (fails on round 142 too).
- New `test/round143_test.dart` (2 tests): the Logo shows the SmartVyapari icon; the name is SmartVyapari on Android,
  Windows and Linux.
