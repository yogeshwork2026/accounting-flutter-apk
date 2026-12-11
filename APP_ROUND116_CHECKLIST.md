# Round 116 – app checklist (version 1.0.116+116)

**Files**
- `plywood_flutter_round116.zip` (app)
- `account_backend_round116.zip` (backend; details in `ROUND116_NOTES.md`)
- `apps/plywood-accounts-round116.apk` (phone)

**Backend update:** no migration. Replace the code and restart. **Deploy the backend together with this APK**: Sales Register and Debtors & Creditors now ask the server for one page at a time.

**APK signature:** this APK is signed with a different key from rounds 112–115. If Android says "App not installed" or "conflicts with an existing package", uninstall the old app first and then install this one. All data is on the server; only the saved login and server address need entering again. If you build the APK yourself with your usual key, `flutter build apk --release` from the zip installs over the old app.

1. **Stuck on "Loading your data…" / the loader:**
   - The app re-uses its connections to the server. Before, every call opened a new one.
   - Every call now has a real time limit that includes reading the answer.
   - The first load gives up after 90 s and shows Refresh / Logout. After 15 s the splash already offers **Try again** and **Logout**.
2. **Session expired** (your log at 11:47): the sign-in page now shows at once, not the endless loader.
3. **Total sale card:** Sales Register loads 30 bills at a time with the totals of all bills. The app no longer freezes.
4. **Debtors & Creditors:** no more `pageSize=100000`. The app gets one page, and the server sends the category rows and counts.

**Please test on the phone that got stuck:**
1. Open the app, then sign in.
2. Open the Dashboard and tap the Total sale card.
3. Open Debtors & Creditors and switch tabs and categories.
4. Search, then print a PDF.

**Tests:** 336 pass, 3 skipped, and 1 fails: `round66 desktop Day Book layout`, which has been failing since round 89. Backend: `scripts/round116_check.js` passes 28 of 28.
