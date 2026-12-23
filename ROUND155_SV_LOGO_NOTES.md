# Round 155 + new SmartVyapari logo (SV growth arrow)

Same code as round 155 (version 1.0.157, build 159). Only the **SmartVyapari** brand's logo changed; the Accounting
brand and the backend are not changed.

## Files
- `SmartVyapari_1.0.157.apk` – round 155 with the new logo. Same package id and saved signing key (SHA-256
  163de355…d674), so it installs over 1.0.155 / earlier as an update – settings and sign-in stay.
- `brand_source/plywood_flutter_round155_both_brands.zip` – round 155 with `brands/` and `tool/set_brand.dart`
  (set to Accounting, like the round 145 both-brands zip). For SmartVyapari:

      dart run tool/set_brand.dart smartvyapari
      flutter build apk --release      /      flutter build windows --release

- Logo picture: `branding/v7/SmartVyapari_logo.png` (2048 × 2048).

## The new logo
- Purple tile (the app's purple), white **S**, green **V** whose right arm is an up arrow (business growth), a thin
  line, and "SmartVyapari" in small letters under the line. Replaces the round 143 book icon, which looked like an
  education app.
- Changed in `brands/smartvyapari/`: phone icon (square, round, adaptive foreground on purple `#4B3DC2`, monochrome
  for themed icons), start-up (splash) logo, `assets/icon/app_icon.png` (logo on the sign-in page and side menu),
  Windows `app_icon.ico`.

## Checks
- APK label SmartVyapari, versionCode 159, signing certificate checked.
- Not tried on a real phone or Windows PC.

## Play Store (added 22 Dec)
- `android/app/build.gradle.kts`: release builds are signed with the **upload key** when `android/key.properties`
  is there (else the debug key, as before). The package id comes from `android/app/brand.properties`, which
  `tool/set_brand.dart` copies: Accounting = `in.accountingproject.accounting`, SmartVyapari = `in.smartvyapari.app`.
- Upload key: `updated/android_signing/playstore_upload/` (`upload-keystore.jks` + `key.properties`). Keep a backup
  copy somewhere safe. To build for Play: copy both files into `android/`, then
  `dart run tool/set_brand.dart smartvyapari` and `flutter build appbundle --release`.
- Built: `playstore/SmartVyapari_1.0.157_playstore.aab` (in.smartvyapari.app, versionCode 159, upload key SHA-256
  7E:17:75:EC…DE:30).
- `in.smartvyapari.app` is a new app for Android: it does not update the sideloaded SmartVyapari
  (in.accountingproject.accounting). For push notifications add an Android app with this package id in Firebase and
  put its google-services.json in android/app/ (no google-services.json was in the project, so these builds have
  push off, same as the earlier APKs built here).
