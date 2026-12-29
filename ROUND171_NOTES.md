# Round 171 – app 1.0.171 (build 176) + backend

Three follow-ups to round 170 (29 Dec): Dashboard Last Entry date, Hindi party names on printouts, and a more exact
Convert to Text. Everything in round 170 is included.

## Deploy
1. Backend: upload `account_backend_round171.zip`. Keep your `.env` and `uploads/`, then run `npm install`, then
   `npx prisma migrate deploy`, then restart. **No new migration and no new `.env` key.**
   - Convert to Text now asks the AI up to three times per photo. A slow answer can take 1–3 minutes. If the server sits
     behind nginx / a proxy with a short time limit, set its read timeout to at least 300 s.
   - Hindi names are kept in `storage/hindi-names.json` on the server. Keep this file when you upload a new version.
2. App: install `Accounting_1.0.171.apk` / `SmartVyapari_1.0.171.apk`. They use the same key and the same package as
   1.0.170 / 1.0.169, so they install over either one. The app needs the new server for the Hindi names; with an
   older server the names just stay in English.

## 1. Dashboard › Last Entry did not move after approving a challan today
- **Cause.** Round 169 took the Last Entry date from each approved entry's **own date** (the date written on the
  challan), not the day it was approved. A challan dated yesterday or earlier and approved today (for example
  GST-2026-27-0417, dated 19-12-2026) therefore left the date where it was. Receipts, payments, purchases and general
  entries had the same problem.
- **Fix.** Each approved entry now counts with the **later** of its own date and the day it entered the books
  (India time):
  - **Challan**: the approval time, the approval date picked on the Approve screen, or the time it was made
    (an Admin's challan that is saved as Approved straight away).
  - **Receipt / Payment / General Entry**: the time it was saved. A Manager's entry is saved only when the Admin approves it.
  - **Purchase**: the time it was approved or last changed.
- Pending, rejected and still-on-Approvals entries still never move it. The date is worked out on the server, so the
  fix works as soon as the server is updated (old phones too).

## 2. Hindi print › party name in Hindi letters
- In a Hindi print, the party name in the **Bill To** box (challans, tax invoices, cash sales, sale returns,
  quotations) and the supplier's name on a purchase print are written in Hindi letters, **by sound**:
  "Yogesh Pandya" → "योगेश पंड्या". English words in a firm name are written by sound too (Traders → ट्रेडर्स), not
  translated.
- The AI on the server (Gemini) writes each name once, and the server keeps it.
- **When it is not sure, the name stays in English.** That covers short forms and codes (SPH, M/s, J.K.), anything the
  AI marks as unsure, and any answer that is not clean Hindi letters or has a different number of words or digits.
  It also stays in English when the server can't be reached.
- How it prints correctly: the PDF library can't join Hindi letters (matras, half letters). The app draws the Hindi
  name with its own text engine, the same one Android uses, with Noto Sans Devanagari, and puts it in the PDF as a
  sharp picture at the size of the name. It was checked by eye: योगेश पंड्या prints with the correct matras and
  the joined ड्य.
- English prints are unchanged. Addresses, products and the other details still stay in English, as in round 170.

## 3. Convert to Text: closer to the photo
- **Two independent readings** of each photo are made at the same time. If they agree line for line, that text is used.
- If they differ, the AI looks at the photo a **third time**, with both readings in front of it. It reads each line
  that differs character by character and writes the final text. If that third look loses lines, the longer reading
  is kept.
- The AI now thinks harder on each reading (PHOTO_TEXT_THINKING, default "high").
- The instructions now ask for a character-by-character copy: capital and small letters, and the spacing between
  numbers and letters, stay exactly as written ("75x39" stays "75x39").
- The round 170 checks are still there: the line count, a second look when lines are missing, and the warning when
  lines may still be missing.
- `PHOTO_TEXT_DOUBLE=off` in `.env` goes back to a single reading (faster, cheaper).

## Tests
- Backend: new `round171_entry_dates_check.js` (11 checks, including "challan dated 19 Dec approved on 29 Dec →
  29 Dec"), `round171_hindi_names_check.js` and `round171_photo_text_check.js` pass. All round 169 and 170 checks pass.
- App: `flutter analyze lib` shows no errors. New `round171_hindi_names_test.dart` (the Hindi name is drawn into the
  Hindi PDF and asked once; unsure, or no server → English). `round170_hindi_print_test`, `round170_photo_text_test`,
  `round109`, `round134`, `round36`, `round132` and `round133` pass.
- APKs: package, version 1.0.171 (176), label, and signing certificate checked (same as 1.0.169 / 1.0.170).
- **Not tried on a real phone, and not with real Gemini.** The Hindi names and the Convert to Text readings were
  tested with the AI answers simulated.
