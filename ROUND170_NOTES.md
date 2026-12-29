# Round 170 – app 1.0.170 (build 175) + backend

All six points of 29 Dec: Incomplete Dealers, GST lookup, Today's Sales card, tab bar scrolling, English / Hindi
printing, and Convert to Text for order photos.

## Deploy
1. Backend: upload `account_backend_round170.zip`. Keep your `.env` and `uploads/`, then run
   `npm install` → `npx prisma migrate deploy` → restart. **No new migration** and **no new `.env` key** this round.
   (A database backup before every deploy is still a good habit.)
2. App: install `Accounting_1.0.170.apk` / `SmartVyapari_1.0.170.apk`. Same key and same package id as 1.0.169, so
   they install over 1.0.169 (build 174). Both are version 1.0.170, build 175.
   No Play bundle was built this round.
3. The app needs the new server for Today's Sales (`/api/reports/today-sales`) and Convert to Text (`/api/ai/photo-text`).
   With an older server the card shows "…" and Convert to Text says it could not read the photo (the photo is kept).

## Changes
1. **Incomplete Dealers**: no Personal-category party is listed at all (Debtors and Suppliers; "Personal",
   "Personal A/c", "Staff Personal" and the like). Every other rule is unchanged. The Dashboard count follows.
2. **GST lookup, "No GST registration found" for a valid GSTIN**:
   - Cause 1: errors from gstinapi.in (402 out of credits, 400, and so on) were shown as "not found", without the reason.
   - Cause 2: a "not found" answer was kept for 5 minutes, on the server and in the app, so typing the same GSTIN again
     gave the old answer without asking again.
   - Fix: only a real "not found" says so. Every other answer shows its reason (for example "…out of credits – add
     credits on gstinapi.in", or "the API key was refused – check GSTINAPI_KEY"). "Not found" is never cached, so a
     GSTIN typed again is always asked again. A found answer is still cached for 5 minutes.
   - **Please check Admin › API Logs › GST at the time of the failed lookup**: a 402 there means the gstinapi.in
     account is out of credits (every lookup, "not found" included, costs one credit).
3. **Dashboard › Today's Sales** card, right after Day Book: today's sales amount, total qty sold (pcs and sq.ft
   shown apart), number of products and bills. Tap it for the Today's Sales page: every product sold, its qty and
   amount, and every party that bought it, with its bills. Filters as on the Day Book: Single date, Date range,
   Month view. Search and CSV export. Pending, cancelled and rejected challans and sale returns are not counted as sold.
   The page is part of the Sales permission; the Super Admin can switch the card off.
4. **Tab bars scroll** across the whole app (Day Book All / Payment / Receipt …, Settings, Reports, Pending Actions
   pills, card strips, tables). Cause: the app's swipe-to-change-tab took the finger before the tab row could scroll.
   Now a finger on a row that scrolls sideways scrolls that row; a swipe elsewhere still changes the tab. The open tab
   is scrolled into view.
5. **Printing in English or Hindi**: every print preview (APK and desktop) has **Paper size · Language · Print** in
   one row. Hindi prints every label in Hindi (titles, columns, totals, Dr / Cr, dates, page numbers, signatures, and
   the amount in words). Names, addresses, products, units, numbers, GST / GSTIN / HSN / CGST / SGST and bill numbers
   stay in English. English prints exactly as round 169. The choice is remembered on the device; Settings › Printing
   setup also has it. A special Hindi font is built into the app so the matras and joined letters print correctly.
6. **Pending Challan and SPH Orders › Convert to Text** (new):
   - After a photo is taken with the camera or picked from the gallery, a sheet asks **Convert to Text** or **Keep Photo**.
   - **Keep Photo**: the photo is sent as before. Nothing changes, and the AI reads it at Dispatch.
   - **Convert to Text**: the AI reads everything written on the photo and puts it in the message box, line by line, as
     written (sizes, codes, quantities, line breaks, gaps between groups). A circled quantity is written in brackets
     ("75x39 (1)"). Hindi stays in Hindi. The user checks the text, edits, adds or deletes, then presses Send. It is sent as
     a normal text message, and Dispatch makes the challan from it as from any typed order.
   - Several photos at once: each is read, and their texts follow one another with a blank line between them, after
     anything already typed.
   - Nothing is lost. If a photo cannot be read (no vision AI on the server, Gemini busy, nothing written), it is kept as a
     photo and the user is told why. "Cancel" on the "Reading the text…" line stops it. Send waits until the reading is done.
   - Accuracy: the AI first counts the written lines, then copies them. If it wrote fewer lines than it counted, or its
     answer was cut off, it reads the photo again with a "second look" and keeps the longer reading. If lines may still
     be missing, the user sees "Some lines may be missing (N of about M read). Check the text against the photo."
     The shop's own product codes are given to the AI to help with unclear handwriting, and the photo is read at full
     resolution (same settings as the challan photo reading).
   - The challan reading now also takes a number in brackets at the end of a line as its qty ("75x39 (1)" = 75x39,
     qty 1), and the AI reads up to 4,000 characters of a typed order (was 1,500), so a long converted list is read in full.
   - Uses the vision AI already set up for photos (GEMINI_API_KEY). Nothing is saved by the reading itself.

## Tests
- Backend: `round170_photo_text_check.js`, `round170_gst_check.js`, `round170_today_sales_check.js` and all
  round 169 checks pass. The server starts.
- App: `flutter analyze lib` shows no errors. These tests pass: `round170_photo_text_test.dart` (6: Convert to Text in
  Pending Challan and SPH Orders, Keep Photo, several photos with one unreadable, server failure keeps the photo, a PDF
  is never converted), `round170_hindi_print_test.dart`, `round109_test.dart`, `round134_test.dart`.
  `round170_test.dart` (Today's Sales and tab scrolling) passed in its own thread. In this build setup its 7 tests stop
  on "a foundation debug variable was changed by the test", the same setup issue that round 169's notes describe (they
  change the test platform and reset it after the check). They show no failed expectation.
- APKs: checked package id, version 1.0.170 (175), label, and that both are signed with the same certificate as
  1.0.169 (SHA-256 16:3D:E3:55…E8:D6:74).
- **Not tried on a real phone.** Convert to Text was tested with the AI answer simulated. It has not been run against
  real Gemini with a real handwritten slip yet. Please try it first with the SPH slip (75x39 with circled quantities).

## Built from
Round 169, plus the four round 170 parts merged here: `updated/round170_gst_dealers/` (points 1 and 2),
`updated/round170_sales_tabs/` (3 and 4), `updated/round170_hindi_print/` (5) and `updated/round170_photo_text/` (6).
Each folder has its own patches and notes.
