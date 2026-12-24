# Round 162 – Party Summary tidy-up, step-by-step Back that keeps the page, Activity Log filters, no long-press "Select all", AI keeps every product (app 1.0.163+166)

App + backend. Tested in the app's tests and backend checks. Not yet tried on a real phone, Windows PC or live server.

## Deploy
1. Backend: `account_backend_round162.zip` → `npm install` → restart. No migration, no new .env value.
2. Phone: `Accounting_1.0.163.apk` / `SmartVyapari_1.0.163.apk` (same key, installs over 1.0.162).
   Play Store: `playstore/SmartVyapari_1.0.163_build166_playstore.aab` (version code 166). Windows: build from the app zip.

## 1. Party Summary
- No mobile number and no category in the header (code and Debtor / Creditor only).
- Overview, Sales and Purchases open and close with a tap on the heading. Overview is open at first; Sales and
  Purchases are closed. Sales and Purchases show their total on the heading line (no separate total line).
- "(month-wise)" removed from the headings.
- Figures: Total Sales is now net of sale returns, the same as the Sales Register and the party's ledger (the returns
  are still shown on their own line); a return is taken off in its month. Counts are of sales only.
- Back from Party Summary: the page under it keeps its tab, filters, rows and scroll (it no longer reloads from the
  start while Party Summary or a ledger is open over it).

## 2. Global Search
A party found in Global Search opens its Party Summary (was: its ledger). The ledger is one tap away there.

## 3. Back, step by step (phone and desktop)
- Back (the arrow beside the heading, the phone's Back, Backspace on the desktop) goes to the page really seen before,
  one page at a time, also from the bottom-bar pages (before: always to the Dashboard).
- The last 4 pages stay alive in the background, so Back shows them exactly as left: tab, filters, category, loaded
  rows and scroll position. Older pages open again with the filters they were opened with.
- Debtors & Creditors / Outstanding: Back leaves the page to the previous page (before, it first undid the tabs and
  categories picked on the page one by one).
- Desktop: the "Back to …" button beside the heading is now "Back" and goes to the page seen before.

## 4. Activity Log
The filter is again All Users / Admin / Manager (All Users by default). With Manager, a list of the Managers appears to
pick one (or All Managers). The Action dropdown is removed.

## 5. Phone: long press
The whole app was one selection area (round 107, meant for copying with a mouse), so a long press anywhere showed
"Select all" and the phone's own menu. On Android / iOS that is off now. Text boxes still select, copy and paste as
usual; chat messages and AI answers can still be selected. The desktop app keeps mouse selection.

## 6. AI – products
- Round 161 (already delivered): a design code written with numbers only ("7102 .72 - 5") is read as a product with
  its qty; when the AI model finds more lines than the rules, its lines are used.
- New: when the AI model's form has FEWER product lines than the order message (rules reading), the rules' lines are
  used – a model answer with a missing product never replaces the full list (AI Assistant, Pending Challan, SPH Orders).
- Unchanged and checked: the same product twice (different qty / rate) stays as two lines; a name that is not an exact
  product shows "Not found" / "Similar products" to pick from (it is never swapped for another product or created by
  itself); nothing is removed unless the user says so.
- Older AI checks give the same results as before.

Tests: app suite all pass except the same 3 older failures (round 112 ×2, round 66); new `test/round162_test.dart`
(Back keeps the Activity Log filter; no selection area on a phone). Updated tests: round 153 (Back leaves Debtors &
Creditors), round 159 (Activity Log filter), round 160 (collapsible Party Summary).
