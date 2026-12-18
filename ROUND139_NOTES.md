# Round 139 – keyboard kept across app switches · several photos with their own text · Alt + I Insert Voucher

App version 1.0.141 (build 143). Backend and app both changed: deploy the backend first.
Round 139 includes rounds 136, 137 and 138.

## Deploy
1. Backend: `account_backend_round139.zip` over the current folder, then
   - `npx prisma migrate deploy` (one new, additive migration: `20270110100000_round139_order_captions`, adds the
     column `caption` to `order_messages`), then `npx prisma generate`, then `pm2 restart`. No `.env` change.
2. App: APK `plywood_accounts_1.0.141.apk` (same signing key, installs over 1.0.140). Windows / Linux: build from
   `plywood_flutter_round139.zip` as before (`flutter build windows --release`).
3. Checks: `node scripts/round139_check.js .` (13 checks, no database). App: `flutter test test/round139_test.dart` (4 tests).

## 1. APK – the keyboard, the text and the cursor stay when you switch apps
- Cause: round 89 took the cursor out of the text box whenever the app went to the background (to fix an empty
  keyboard-sized space), so the keyboard could never come back.
- Now, when you switch to another app and come back:
  - you are on the same page, in the same box, with the same text, and the cursor is where it was (also a selected
    part of the text stays selected);
  - if the keyboard was open before, it opens again by itself;
  - if no box was being typed in, nothing opens.
- If Android closes the whole app while it is in the background (low memory), the app opens again on the same page
  (within 15 minutes, same login) and the box that had the cursor gets its text and cursor back. This is done only
  when that box is still empty and has the same label, so nothing is overwritten. Password boxes are never kept.
- The round 89 fix (no empty space at the bottom when the keyboard is closed) is kept.

## 2. Pending Challan & SPH Orders – several photos, each with its own text
- In the message box, pick or take 2 or more photos: a small box shows **under each photo** for that photo's own text
  (e.g. `2 Pcs`). The big box below is the **common text** for all the photos (party name, Cash or STP …). Send makes
  ONE message. In the chat each photo shows its own text on it.
- Dispatch reads each photo with its own text, before the photos are put together, so quantities are never mixed up:
  - a qty alone (`2 Pcs`, `2`, `qty 2`, `2 nag`) → the product on that photo;
  - a product with a qty (`VED 263 – 2 pcs`) → that product of the photo (a product the photo did not show is added);
  - the text wins over a qty read on the photo, and the confirmation says so;
  - a party name / Cash or STP / date in a photo's text counts for the whole order when the common text has none.
- The common text is used for every photo that has no text of its own. Example 2 (one photo, common text
  `2 Pcs, Party Name`) → that product × 2 for that party.
- All photos of one order make **one challan** (never one per photo). The Dispatch conversation lists each photo's
  text first, so it can be checked. As before, a photo order is never saved by itself: it waits for Save as shown.
- Photos sent as **separate messages** (one photo per message, each with its own text, then the party name as a text):
  Dispatch on one of them still takes the member's other photos of the last 10 minutes and the short text after
  them (round 95 / 96). Now each photo's own text goes with that photo (before, all texts were joined and the
  quantities got mixed up).
- Same for Pending Challan and SPH Orders (SPH keeps its fixed party).

## 3. Ledger – Alt + I (Insert Voucher, as in TallyPrime) – desktop app
- On Accounts › Ledger, a party's ledger (Debtors / Creditors › Ledger, Statement of accounts) and the book statements:
  pick an entry with ↑ / ↓ (or click it) and press **Alt + I**.
- The new entry form of the **same kind** opens (Receipt → Receipt, Payment → Payment, Sale → Challan, Purchase →
  Purchase, General entry / Journal → General Entry, Contra → Transfer, Expense / Income → Expense / income) with the
  **date of the picked entry** already filled in. On a party's ledger, Receipt / Payment / Challan / Purchase also
  have that party filled in.
- On the Opening row (no entry behind it) a short list asks which kind of entry to insert, on that date.
- After saving, the entry is in the ledger on that date, in date order (within the same day it comes after the
  entries already there).
- An inserted entry does not bring back or overwrite the draft of a New Challan / Purchase that was left open.
- F1 (keyboard help) lists Alt + I.

## Checks
- Backend: `round139_check` 13 checks pass; `round138_check` and `round137_check` still pass.
- App: `flutter analyze` no errors. New `test/round139_test.dart` (4 tests): keyboard and cursor back after an app
  switch, nothing opened when no box was in use, Insert Voucher kind / date, Alt + I in a ledger list.
