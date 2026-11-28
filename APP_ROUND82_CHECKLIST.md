# App round 82 checklist

## 1. Date of birth & Anniversary date (Debtors / Creditors)
- [ ] New / Edit customer and supplier: "Date of birth" and "Anniversary date" (optional) under the details.
- [ ] Calendar opens; year list goes back to 1900; future dates are not offered; × clears the date.
- [ ] Party details page shows both dates.
- [ ] Dashboard > Incomplete dealers counts parties without them; the list has Date of birth / Anniversary columns
      and Export includes them. Tap a row → Edit party → fill the dates → Save → the row goes away (when complete).

## 2. Firebase files (never in git)
| File | Where (exact name) |
|---|---|
| Service account JSON (Firebase > Project settings > Service accounts > Generate new private key) | server: `account_backend/firebase/firebase-service-account.json` |
| google-services.json (Android app, package `in.accountingproject.accounting`) | `plywood_flutter/android/app/google-services.json` when you build the APK on your PC, or the GitHub secret `GOOGLE_SERVICES_JSON` when GitHub builds it |

- The zips have NO file with these names any more – only `*.example.json` to show the shape.
- Both names are in `.gitignore` (any folder), so git never adds them and `git pull` never touches them.
- If a dummy was already pushed: `git rm --cached <path>` → commit → push (the file stays on your PC).
- Without the real files the backend and the APK work as before, only without push.

## 3. Windows app on old Windows (MSVCP140.dll crash 0xc0000005)
- Cause: the build PC has a newer Visual C++ than the client PC (client MSVCP140 14.34; new builds need 14.40+).
- Fix 1: the Release folder now carries msvcp140.dll / vcruntime140.dll / vcruntime140_1.dll next to
  plywood_accounts.exe, so the app no longer depends on the PC's old copy (any setup packing the Release folder works).
- Fix 2: compiled with `_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR` (works with old runtimes too).
- Fix 3: GitHub Actions now also gives `plywood-accounts-windows-setup` (Inno Setup, `windows/installer/plywood_accounts.iss`),
  which installs the latest VC++ runtime quietly.
- [ ] After the GitHub build: the Release folder / setup contains msvcp140.dll (the "Visual C++ runtime" step lists them).
- [ ] Install on the old PC that crashed → app opens.

## 4. New Android package name: `in.accountingproject.accounting`
- Was `in.plywoodaccounts.plywood_accounts` (android namespace / applicationId, Kotlin folder, Linux app id, Windows company).
- Android sees this as a NEW app: uninstall the old APK on every phone, then install the new one (log in again).
- In Firebase (project name: accounting-project) add the Android app with exactly this package name.

## 5. Many shops, one Firebase project
- One Firebase project, one service account file on the server and one google-services.json in the app serve all shops.
- Each phone's token is saved with its shop and user; a shop's chat / approval push goes only to that shop's
  Managers / Admins. A phone that logs into another shop moves to that shop (checked with 2 shops: no cross-shop push).
- Nothing to set per shop.
