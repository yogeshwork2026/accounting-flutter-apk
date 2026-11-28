# App – Round 81 checklist (built on round 80)

Needs the **round 81 backend** (one DB migration – see its ROUND81_NOTES.md).

## New: Pending Orders & SPH Orders (Dashboard cards, every user)
- Dashboard: two new cards on top – **Pending Orders** and **SPH Orders** – with the number of orders waiting and the
  number of new messages. A tap opens the group chat.
- WhatsApp-style group chat of all Admins and Managers: text, photo (camera / gallery) and documents (PDF, Word, Excel).
  Sender name, message and time on every message; date-wise ("Today", "Yesterday", "26 Nov 2026"). New messages appear
  by themselves for everyone (green "Live" dot at the top right).
- **Dispatch** on every message → the AI Assistant opens (popup on desktop, sheet on the phone) with that message
  (text, or the photo / PDF attached). It is the same AI Assistant challan flow: it asks only what is missing (bill
  type, date, party, unknown product …), shows the final form, Confirm saves the challan as **Pending**, and the
  message is removed from the chat for everyone.
- While one member is dispatching, everyone else sees "🔒 <name> is dispatching" and cannot press Dispatch. If that
  member closes the AI popup, or the app / phone / network goes off, the button comes back for everyone (at once on
  close, within ~75 s otherwise). One message can never make two challans.
- **SPH Orders**: the party is fixed – **SPH 31/10/2026** – the AI never asks for it. (Add this party once in Debtors
  with exactly this name.)
- Delete: the sender or the Admin can delete a message (not while it is being dispatched).

## Notifications
- Bell: unread chat messages come first ("SPH Orders · Ram Manager: …"). A tap opens that group, scrolls to the
  message and highlights it. Opening the group clears them.
- Approval alerts (challans / purchases waiting) are now shown to the **Admin only**.
- App open: a small popup for a new message (not shown when you are already in that group).
- Android, app closed / in the background: Firebase push notification; a tap opens the group at that message.
- Windows / Linux: Firebase has no push for desktop apps. While the app is running (also minimised) messages arrive
  live, and a Windows / Linux desktop notification shows when the window is not in front. When the app is fully
  closed nothing can arrive – the unread messages are under the bell the next time it is opened.

## Firebase (push) – what to add
1. Firebase console → your project → Add app → **Android**, package name `in.plywoodaccounts.plywood_accounts`
   → download **google-services.json** → put it in `android/app/` (GitHub build: repository secret
   `GOOGLE_SERVICES_JSON` with the whole file; the workflow writes it).
2. Backend: Project settings → Service accounts → Generate new private key → put the JSON file on the server and set
   `FIREBASE_SERVICE_ACCOUNT_FILE=/path/to/file.json` in backend/.env, restart.
Without these the APK builds and everything works, only without push.

## Changed / new files
- New: `lib/pages/order_chat.dart` (chat page + Dispatch), `lib/core/live.dart` (live connection), `lib/core/push.dart`
  (push + desktop notifications), `android/app/src/main/kotlin/.../PushService.kt`, `test/round81_test.dart`.
- `lib/pages/assistant.dart` – a separate chat for each Dispatch (`AiChat.forDispatch`), the page can open inside a
  popup with its own title; the main AI Assistant chat is not touched.
- `lib/pages/dashboard.dart` (2 cards), `lib/app/ctl.dart` (live events, push, counts), `lib/app/shell.dart` (chat
  pages fill the screen, chat icon in the bell), `lib/core/logic.dart` (pages for every user), `lib/pages/registry.dart`,
  `lib/ui/huge_map.dart`, `lib/main.dart`.
- Android: `MainActivity.kt` (push channel), `AndroidManifest.xml` (notification permission, FCM service),
  `app/build.gradle.kts` + `settings.gradle.kts` (Firebase; also fixed the package name – it had backticks
  `` `in`.plywoodaccounts… `` that made the APK build fail), `.github/workflows/build.yml`.

## Test
1. Dashboard → both cards. Pending Orders → send a text, a photo, a PDF. Second login (phone) sees them at once.
2. Dispatch on the text → AI asks only what is missing → Confirm → "Challan … created (Pending)", the message is gone on
   both devices; the challan is in Challans → Pending approval.
3. Press Dispatch on device A; on device B the button shows "A is dispatching". Close the popup on A → B can dispatch.
4. SPH Orders → Dispatch → party is SPH 31/10/2026 without asking.
5. Manager sends a message → Admin's bell → tap it → group opens, message highlighted.
6. Phone with the app closed (after the Firebase setup) → a push arrives; tap → that group and message.

## Tests
`flutter test` – 195 passed (190 old + 5 new). `flutter build linux` and `flutter build apk --debug` (with and without
google-services.json) built here; the chat, Dispatch, lock, SPH and bell-highlight were tried on the Linux build with
the round 81 server.
