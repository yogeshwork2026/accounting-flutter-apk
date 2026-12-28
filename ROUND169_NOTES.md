# Round 169 – app 1.0.169 (build 174) + backend

All ten points of 28 Dec, plus the two issues reported the same day (receipt / challan amount, "number used on another device").

## Deploy – read first
1. **Take a database backup before you deploy.** One migration (party management) unticks URP on every party, and
   that cannot be undone without the backup.
2. Backend: upload `account_backend_round169.zip`. Keep your `.env` and `uploads/`, then run
   `npm install` → `npx prisma migrate deploy` → restart. There are **3 new migrations** (all are applied in order by the one command):
   - `20270116100000_round169_party_gst_urp` – GSTIN no longer unique; URP unticked on every party (backup first).
   - `20270116110000_round169_receipt_for_challan` – new column `vouchers.for_challan`; old receipts whose narration says
     "Received on approval of <challan>", "Received for <challan>" or "Advance adjusted on <challan>" are linked to that challan.
   - `20270116120000_round169_stock_journal` – Stock Journal (only adds things to `stock_movements`).
3. App: install `Accounting_1.0.169.apk` / `SmartVyapari_1.0.169.apk` (same key, installs over 1.0.168). No Play bundle
   built this round; the next one must be build 173 or higher.

## Changes
1. **Payment Due Reminder**: Tue / Thu / Sat 10:30 AM; only Debtors we have to receive money from (no Creditors, no
   Personal, no zero or settled balance), oldest unpaid challan 40–59 days old; with the statement PDF.
2. **Weekly Statement**: Monday 10:00 AM; same rule (Debtors with money to receive only); with the statement PDF.
3. **Stock Journal (Alt + F7)**: new page under Product Inventory and in the Create list. Source (consumption) and
   Destination (production) lines, same or different categories, manufacturing, consumption and stock adjustment.
   Numbers SJ-1, SJ-2 …; stock, godown stock, average cost and the Product Ledger all count it. No account entry (as Tally).
4. **Challans › Approved › ⋮ › Collect Payment**: opens the Receipt form with the challan, the party, the account
   that still has money due on it, and the amount still due filled in. Pick or change the account and "Received in", then save.
   The receipt is linked to the challan (`forCh`): it clears **that challan first**; anything over goes to the oldest dues.
5. **Fixed assets**: Create › Fixed asset (admin) and Capital page › Fixed assets. Dr Fixed asset / Cr Capital; shown in
   Capital, the Dashboard Capital card and the Balance Sheet. No depreciation yet.
6. **Dashboard**: "First Entry 07 Nov 2026 · Last Entry <latest approved challan / purchase / receipt / payment / general entry>"
   under the filters; it moves by itself when a newer entry is approved.
7. **Duplicate GST numbers allowed** on parties; the GST lookup now also fills the mobile number when the API has one.
8. **Incomplete Dealers** lists Personal-category Debtors.
9. **URP** unticked on all parties (migration); a party with no GSTIN and no URP tick is listed in Incomplete Dealers.
10. **Account Name**: no GST picked by default; a party without one is listed in Incomplete Dealers, and Receipt / Payment
    ask you to pick the account.

### Fix: receipt shows a challan with one amount, the challan opens with another (RCP-0597 / CASH-2026-27-0555)
- **Root cause.** RCP-0597 (₹7,700, STP) was made when CASH-2026-27-0628 was approved ("Received on approval of …0628").
  But the app and the server did not store which challan a receipt was for. Every receipt was applied to the party's
  **oldest unpaid challan first**, so the ₹7,700 went to CASH-0555 (18 Dec, ₹16,500, part-paid by 5 receipts), and
  CASH-0628 stayed unpaid. The receipt page then showed "CASH-0555 ₹7,700" under a column called "Amount", which looks like the
  bill's amount, while the challan's own amount is ₹16,500. The figures were correct sums, but the link and the label were wrong.
- **Fix.**
  - A receipt now remembers its challan (`forCh`) when it is made on approval, from Collect Payment, from a challan's
    Payments, or as "Advance adjusted on <challan>". It clears that challan first, on the phone and on the server
    (ledger, Pending Summary, challan list "paid / due").
  - Old receipts are linked by the migration above, from their narration, so RCP-0597 now clears CASH-0628.
  - "Bills cleared by this receipt" now has two columns: **Bill amount** (the amount the bill opens with) and
    **Cleared by this receipt**. The Receipt list says "CASH-0555 ₹7,700 of ₹16,500" when a receipt pays only part of a bill.
- A receipt made from the Receipt page without a challan still goes oldest first, as before.

### Fix: "Receipt number RCP-0564 was just used on another device – this entry is saved as RCP-0568"
- **Root cause.** Receipt numbers (RCP-…) are one series for the GST and the STP account. In the **GST-only view** the
  server leaves the STP entries out of the book, and the "highest number used" that the app starts from was worked out from
  that same book. So the app picked the next number after the highest **GST** receipt, a number an STP receipt already had,
  and the server moved the entry on and showed this note. (It also happens, rightly, when another phone saved receipts
  after this phone loaded the book.)
- **Fix.** The server now works out the highest number of each series from the whole book, whatever the view, and sends it
  with the full book too. After a number is moved once, the app also goes on from the new number, so the note does not repeat.

### Follow-ups (build 174)
- **Due Debtors reminder list**: new search box at the top. It finds a party by name or mobile and shows "N of M".
- **Stock Journal**: each line now has a **Product Category** box before Product, and Product lists only that category's
  items ("All categories" shows all). A qty typed in a Source (top) line fills the matching Destination (bottom) line
  while that one is empty or still auto-filled. You can change it.
  Tally rule checked: the source and destination items keep their own units, and the quantities (and values) do not have
  to be equal, e.g. for manufacturing, cutting or wastage. Tally does not block this, so the app does not either. It shows
  a small note when the units or total qty differ. Source: https://help.tallysolutions.com/stock-journal/
- **Challan › Payments**: this is not a copy of Collect Payment. It changes or deletes money already received on the
  challan. It is kept and renamed **Edit Payments** so the two are not confused.
- **Dashboard**: the First / Last Entry dates use the AI Assistant icon's colour (green in GST, orange in GST + STP).
  Their behaviour is unchanged.
- **Incomplete Dealers**: Personal-category Debtors are no longer listed. Every other rule is unchanged (suppliers are
  still checked as before).

## Tests
- Backend: checks of rounds 150–169 pass (`round169_collect_payment_check.js`, `round169_whatsapp_check.js`,
  `round169_dashboard_check.js`, `round169_fixed_assets_check.js`, `round169_party_check.js`). The stock journal check
  (`round169_stock_journal_check.sh`) needs a running server.
- Real database (MariaDB): all migrations apply on an empty database; a Collect Payment receipt clears its own challan
  (challan list paid / due, Pending Summary, `/data`); an old "Received on approval of …" receipt is linked by the migration.
- App: see the test line at the end of this file.
  `flutter analyze lib` shows no errors. New tests pass: `round169_collect_payment_test.dart` (9), `round169_stock_journal_test.dart`,
  `round169_party_test.dart`. Full suite in this setup (Flutter 3.47.9): every test that fails also fails on the round 168
  code in the same setup (mostly "a foundation debug variable was changed by the test", a test-setup issue, plus the same
  round 66 / round 112 tests as before). `round61` and `round109` were updated for the new URP rule (no GSTIN → tick URP to save).

## Built from
Round 168 + the six round 169 parts (WhatsApp schedules, Stock Journal, Collect Payment, Fixed Assets, Dashboard dates,
Party management), merged here. Their own notes are in `updated/round169_*/`.
