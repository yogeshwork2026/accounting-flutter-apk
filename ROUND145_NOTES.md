# Round 145 – two apps from one code: Accounting and SmartVyapari

App version 1.0.147 (build 149). **App only** – backend not changed (keep `account_backend_round144.zip`).
Round 145 includes rounds 136 to 144. The two apps work exactly the same; only the name and the logo are different.

| | Accounting | SmartVyapari |
|---|---|---|
| Name (phone, window title, .exe details, sign-in page, notifications) | Accounting | SmartVyapari |
| Phone icon + start-up screen | old Timber & Plywood logo (as up to round 142) | purple book with S V (round 143) |
| Windows icon (.exe, taskbar) | old icon | new icon |
| Logo in the app (sign-in, side menu) | the plain box (as up to round 142) | the S V icon |
| Side menu, under the company | "Accounting Suite" | "SmartVyapari" |
| AI Assistant first line | "Welcome to your AI Accounting Assistant!" | "Welcome to SmartVyapari AI Assistant!" |

## Phone
- `Accounting_1.0.147.apk` or `SmartVyapari_1.0.147.apk`.
- Both use the same package id (`in.accountingproject.accounting`) and the project's saved key (same as 1.0.146 and
  1.0.129 – 1.0.142), so either one installs over the other or over 1.0.146 as an update – settings and sign-in stay.
  The same phone has one of the two at a time (installing the other one switches the name and logo).

## This zip: Accounting
- This zip is set to **Accounting** (name "Accounting", old logo). Build as usual:

      flutter build apk --release        (phone: build/app/outputs/flutter-apk/app-release.apk)
      flutter build windows --release    (Windows)

- Name / logo settings for the app are in `lib/core/brand.dart` and the usual icon files.
- APK signing: put the project's saved key (`updated/android_signing/debug.keystore`) at
  `%USERPROFILE%\.android\debug.keystore` (Windows) or `~/.android/debug.keystore` before `flutter build apk`, so
  the APK installs over the old one.

## Checks
- `flutter analyze`: no errors. `flutter test`: all pass except the old round 66 "desktop Day Book layout" test (as before).
- Round 143 / 144 tests pass with the Accounting brand.
- Both APKs: label checked (Accounting / SmartVyapari), versionCode 149, same signing certificate as 1.0.146
  (SHA-256 163de355…d674).
- Not tested here: a real Windows build or phone (built on Linux with Flutter 3.50.3).
