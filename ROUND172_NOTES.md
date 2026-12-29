# Round 172 – app 1.0.172 (build 177) + backend

Convert to Text (Pending Challan and SPH Orders): faster, and it answers in time. Everything in rounds 170 and 171
is included.

## Deploy
1. Backend: upload `account_backend_round172.zip`. Keep your `.env`, `uploads/` and `storage/hindi-names.json`, then
   run `npm install`, then `npx prisma migrate deploy`, then restart. **No new migration and no `.env` change needed.**
2. App: install `Accounting_1.0.172.apk` / `SmartVyapari_1.0.172.apk`. They use the same key and package as
   1.0.169–1.0.171, so they install over any of them.
3. **The server matters most.** The timeout came from the server. If the server is updated, the fix works even with
   the 1.0.170 / 1.0.171 app. The new app adds the smaller upload.

## Why it timed out ("The AI took too long to answer")
- The server cuts every AI request at **110 seconds** (`AI_REQUEST_TIMEOUT_MS`), so the app always gets an answer.
- Convert to Text in round 171 read each photo **twice with high thinking** at the highest picture quality (2400 px,
  ultra-high media resolution). If the two readings differed, it made a **third** reading, and when lines looked
  missing, a **fourth**. These ran one after the other, and each call could wait up to 90 seconds (longer with the
  backup models).
- So one slow Gemini answer was enough to pass 110 seconds. Round 170 (one reading, but ultra-high quality and up
  to 90 s per call, plus a possible second look) could also go over on a slow day.

## What changed
- **A time budget per photo** (`PHOTO_TEXT_BUDGET_MS`, default 60 s). Every AI call gets only the time that is left,
  so the answer is always back well before the 110 s limit. Several photos are read side by side, each with its own budget.
- **Faster readings:**
  - The photo is read at 2000 px with high (not ultra-high) quality and low thinking. A handwritten slip is still
    sharp, and Gemini usually answers in a few seconds.
  - The two readings still run side by side, so the second costs no extra wait. When the first is back, the second
    gets at most 8 more seconds; if it is later, the first is used.
  - The third look (when the readings differ) and the second look (when lines are missing) run only while time is left.
- **Smaller upload from the phone:** a large photo is sent at 2000 px (JPEG 85) for Convert to Text. Keep Photo still
  sends the full photo.
- The line under the photo says "Reading the text of the photo… (usually 10–30 s)".
- **Accuracy rules added, from Rahul's slips:**
  - Leave out faint pressed-in writing from the page above, writing on other papers or boxes in the photo, and the
    pad's printed brand, logo and address (Maxton / Flybird).
  - Keep "श्री" at the top, "बाकी …" lines, Hindi words such as "शीट", and thicknesses such as ".8mm", "1.mm" and
    "7.2" exactly as written.
  - When a total is written under the list (for example the 30 under the PINE list), the AI checks that the circled
    quantities add up to it, and looks again at the digits if they don't.
- Settings in `.env`, all optional: `PHOTO_TEXT_BUDGET_MS` (60000), `PHOTO_TEXT_THINKING` (low),
  `PHOTO_TEXT_PX` (2000), `PHOTO_TEXT_RES` (high), `PHOTO_TEXT_DOUBLE` (on; `off` = one reading only, the fastest),
  `PHOTO_TEXT_GRACE_MS` (8000).

## Tests
- Backend:
  - New `round172_photo_text_speed_check.js`: a very late second reading does not hold the answer (the first is used
    3 s later), every call stays inside the budget, no third look without time, and two failures give a clear error.
  - `round170` / `round171` photo text checks and every round 169–171 check pass.
- App: `flutter analyze lib` shows no errors. `round170_photo_text_test`, `round171_hindi_names_test` and
  `round170_hindi_print_test` pass.
- APKs: package, version 1.0.172 (177), label and signing certificate checked.
- **Not tried with real Gemini.** This build machine has no Gemini key, so the speed and the readings of the five slips
  were tested with simulated AI answers only. The server log now prints how long each photo took
  ("📝 [photo-text] N line(s) … in X s").
