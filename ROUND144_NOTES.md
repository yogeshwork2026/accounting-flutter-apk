# Round 144 – WhatsApp question on Approve · night messages at 9:00 AM · photo viewer · edit each photo's text · AI with several photos · app name

App version 1.0.146 (build 148). **Backend and app both change.** Round 144 includes rounds 136 to 143.

## Deploy
1. Backend: `account_backend_round144.zip` → `npm install` → restart (no database change, no new .env value).
2. Phone: install `SmartVyapari_1.0.146.apk`.
   **Signing key:** 1.0.146 is signed with the project's saved key (`updated/android_signing/debug.keystore`), the same
   key as 1.0.129 – 1.0.142. Round 143's `SmartVyapari_1.0.145.apk` was signed with a different key by mistake (that key
   was not kept), so Android will not install 1.0.146 over 1.0.145 ("App not installed" / "package conflicts"). On a
   phone that has 1.0.145: uninstall SmartVyapari once, then install 1.0.146 and sign in again (the books are on the
   server – nothing is lost; only the phone's own sign-in and app settings start fresh). Phones on 1.0.142 or older
   update directly. Every later APK uses the saved key again.
   Windows / Linux: build from `plywood_flutter_round144.zip` as before (`flutter build windows --release`).
3. Checks: `node scripts/round144_check.js .` (backend, no database: 22 checks) and `flutter test test/round144_test.dart` (6 tests).

## 1. Approve challan → "Do you want to send the WhatsApp message and PDF to the party?"
- After Approve (all the usual checks passed) the app asks, with the party's name: **Yes** sends the WhatsApp message
  and the challan PDF, **No** approves the challan and sends nothing. Closing the question (✕ / Back) approves nothing –
  the approval window stays open.
- Asked only when WhatsApp after approval is on (Settings › WhatsApp "Challan approved" ticked, set up on the server, and
  allowed by the Super Admin). When it is off nothing is asked, as before.

## 2. Approved between 9:00 PM and 9:00 AM → sent at 9:00 AM
- The server decides by India time. Yes between 9:00 PM and 8:59 AM: the message is **not** sent; it is kept with its
  PDF (WhatsApp Activity / Challan › Activity show it as Pending, "will be sent at 9:00 AM"). The question says so too.
- At 9:00 AM the server sends every kept message, one after the other. If the server was off at 9:00, they go as soon
  as it is back (any time until 9:00 PM).
- Each message only once: one record per challan; a second Approve, a second phone or a retry adds nothing; each kept
  message is taken by one run only (checked in the database), even with two runs at the same moment.
- A challan that is no longer approved by the morning (or WhatsApp turned off in the meantime) is not sent – it is
  marked Failed with the reason.
- From 9:00 AM to 9:00 PM nothing changes: sent at once.

## 3. Photo viewer (Pending Challan, SPH Orders, AI Assistant)
- One full-screen viewer everywhere (black background; the page no longer shows through).
- The whole photo first, at its own quality (full size, sharp when zoomed). Zoom: pinch, mouse wheel, double tap (again:
  back to the whole photo), and the − / Fit / + buttons (keys + − 0 on a computer), up to 10×; drag to move.
- A tap on the photo no longer closes it (that closed the viewer in the middle of a zoom). Close with ✕, Back or Esc.
- Several photos of one message: swipe (or the arrows / ← →) from one to the next, "2 / 3" at the top and the
  photo's own text under it. Swiping is off while a photo is zoomed, so dragging moves the photo.
- AI Assistant: a saved chat opened again showed only the small 320-pixel preview (blurred when zoomed). Now the full
  photo is kept on the phone / PC (newest 300, 60 days), and – when the shop keeps AI files in Wasabi – loaded from
  the server on any device (new `GET /api/ai/file?key=…`, only the shop's own AI photos). Old chats from before this
  round have only the preview.

## 4. App name on the phone
- The name is now one Android resource (`app_name` = **SmartVyapari**) used by the app and its launcher entry, so App
  info, Recents, notifications and the launcher all get the full name, never a short one.
- Please note: the text under the icon is drawn by the phone's launcher, not by the app. When the launcher's font is
  large or its grid has many columns, it cuts any name of 12 letters ("SmartVyap…") and no app setting can stop that.
  On the phone: Home screen settings → a smaller icon / text size or fewer columns (or "two-line app names" where the
  launcher has it) shows the full SmartVyapari.

## 5. Edit message: each photo's text and the common text separately
- Edit on a message with several photos opens the same layout as sending: each photo (small picture + number) with its
  own text box, then "Common text for all photos". Each text is saved back to its own photo; the common text stays the
  message text – nothing is mixed. A photo can be opened from there to check it.
- A Pending order then shows Try Again, as before, and the AI reads the new texts.
- Server: `PUT /api/order-chat/messages/:id` takes `{ text, captions: { <photo id>: text } }` (older apps: text only).

## 6. AI – several photos, each with its own text, and a common text (Pending Challan and SPH Orders)
- Root cause of the screenshot (photo 1 "3", photo 2 "1", common "Balajee Plywood Sujangarh"): the shade card on photo 1
  was read as the same product twice (1394 SYT GARNET ×2). With two products on the photo the "3" could not be put on
  one, so the AI asked the qty of 1394 SYT – twice, once per copy (it looked like a loop) – and the challan got
  1394 SYT twice.
- Now:
  - the same product read twice on one photo is one product (two rows that each have a qty, e.g. a handwritten slip,
    stay two rows)
  - the photo reading marks the sample the customer points at (pin, tick, circle, finger) or the one in the middle;
    a photo with one qty and several labels → the qty goes to that sample, the labels at the edges are left out (said
    in the reply)
  - several different products on a photo with one qty and nothing marked → the AI asks once "Photo 1 has '3', which
    product?" with the products as buttons (or "Keep all products"); not understood twice → all are kept and their qty
    asked – never a loop
  - "3 Sheet / PCS" is read as qty 3 (before, "/ PCS" could become a product)
  - "Found" in the list also when the product is found by the code on the label (1331 SYT | SILK GREY was shown as
    "similar" while the form had found it)
  - Dispatch: a photo question ("which product?", "one challan or one per photo?") is part of the challan flow – before,
    it was taken as "the flow ended" and the order was read again as plain text, losing each photo's own text
- Results (checked with the photo readings given, no AI key): Example 1 → 1394 SYT × 3, 1331 SYT × 1 for Balaji Plywood
  Sujangarh; Example 2 → × 3, × 5, × 1, one challan.

## Checks
- Backend: `node scripts/round144_check.js .` – 22 checks pass. Rounds 99, 95, 98, 105, 131, 136–140 and 139 checks still
  pass (round 65 has the same 2 old failures as round 140).
- App: `flutter analyze` – no errors. `flutter test` – 436 pass; the only failure is the old round 66 "desktop Day Book layout" test (fails on round 143 too). `flutter test test/round144_test.dart` – 6 pass (Approve asks; No sends nothing;
  ✕ approves nothing; night note; the viewer: fit, zoom in / out / fit, double tap, no swipe while zoomed, swipe, own
  text, closes only with ✕).
- Not tested here: a real phone, a real MSG91 send and the real vision model (the photo readings were given in the
  checks). Please try one night-time approval and one Pending Challan order with 2–3 photos.
