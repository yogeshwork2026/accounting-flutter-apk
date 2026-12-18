# Round 138 – General Entry same party · keyboard on Dashboard, lists and Orders · one-row list bar

App version 1.0.140 (build 142). Backend and app both changed (backend: one small change). Deploy the backend first.
Round 138 includes rounds 136 and 137.

## Deploy
1. Backend: `account_backend_round138.zip` over the current folder. No migration, no `.env` change.
   `npx prisma generate`, then `pm2 restart`.
2. App: APK `plywood_accounts_1.0.140.apk` (same signing key, installs over 1.0.139). Windows / Linux: build from
   `plywood_flutter_round138.zip` as before (`flutter build windows --release`).
3. Checks: `node scripts/round138_check.js .` (7 checks, no database). App: `flutter test test/round138_test.dart` (4 tests).

## 1. General Entry – the same party on Credit and Debit
- Cause: the **Select Party** list under Add Party hid every party already used anywhere in the entry, so a party on
  Credit could not be picked again on Debit (the search box above did not hide it, which is why it showed there).
- Now the list hides a party only when it is already on the **same side in the same ledger**. The same party can be
  picked on Credit and on Debit.
- When the party is already on the other side, the new line takes the other ledger by itself (Cr STP → Dr GST, or the
  reverse), so the entry is ready to save as the STP ↔ GST transfer of round 137. The same party in the same ledger on
  both sides is still refused with a message.

## 2. Desktop Dashboard – keyboard
- The **Challans** card has the cursor (a purple ring) when the Dashboard opens.
- ← → ↑ ↓ move to the card in that direction (the Pending Challan / SPH Orders cards and the Pending Actions cards too).
- Tab / Shift + Tab: next / previous card. Enter (or Space) opens the card, the same as a click.
- **Backspace** goes back to the page seen before (any page, desktop app). It does nothing while typing in a box, or
  while a pop-up or an entry form is open (Esc closes those), so no typed work is lost.

## 3. Pending Orders & SPH Orders
- Cause of the "sidebar scrolls": these pages have their own chat list that runs from the bottom, and the arrow keys
  were sent to the biggest list that runs from the top, which was the left menu.
- Now the left menu is never scrolled by the arrow keys (on every page), and only the order list scrolls.
- The left menu is **minimized** when Pending Orders or SPH Orders opens, and comes back as it was on the next page
  (if the user opens / closes it on the Orders page, that choice stays).
- Keys on the order list (it has the cursor when the page opens; the newest order is picked):
  ↑ / ↓ the order above / below (older ones load when the top is reached) · Enter opens the order (as a click) ·
  **Ctrl + Enter** presses its Dispatch · Home / End oldest / newest · ← / → switch between Pending Orders and SPH
  Orders · Page Up / Down scroll · typing a letter goes into the message box.
  Dispatch is on Ctrl + Enter (not plain Enter) because it starts the AI challan at once.

## 4. Challans page (desktop app)
- Hidden: the eye (View) button in Action, and the **No**, **Total** and **Profit** columns. A click (or Enter) on the
  row still opens the challan. Search by number, PDF, Print, Share, Approve, Edit, Delete are as before.
- The Sales page and the phone app keep these columns.

## 5. Challans, Sales, Purchases, Quotations – one-row bar (desktop app)
- One row: Search · Filter icon · All / Tax / STP · period (All time …) · Share · PDF · + New, 8 px apart and
  centred on one line. A narrow window (or a collapsed screen) falls back to the two rows so nothing is cut off.
- Purchases and Quotations did not have **All / Tax / STP**; they have it now (it filters the list, the tabs, PDF and
  Share). Quotations needs this round's backend for the filter (`GET /api/quotations?bill=GST|CASH`).

## 6. Entry lists – keyboard (desktop app)
- Every list whose rows open an entry (Challans, Sales, Purchases, Quotations, Receipt, Payment, Expenses, General
  Entry, Day Book, Debtors, reports …): the **first entry is picked** when the list opens (highlighted, with a purple
  bar on the left), unless the cursor is already in a text box.
- ↑ / ↓ move between entries, Tab / Shift + Tab too (after the last entry Tab goes on to the page numbers), Enter
  opens the entry, Home / End first / last. Clicking a row moves the cursor there.
- F1 (keyboard help) lists the new keys.

## Checks
- Backend: `round138_check` 7 checks pass; `round137_check` still passes.
- App: `flutter analyze` no errors. `flutter test` passes, except the old round66 "desktop Day Book layout" test (same
  as before). New `test/round138_test.dart`: Dashboard cards, entry list keys, Backspace, one-row bar.
