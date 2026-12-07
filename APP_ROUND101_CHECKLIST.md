# App round 101 (needs backend round 101)

Files: `plywood_flutter_round101.zip` (app), `account_backend_round101.zip` (backend, no migration – replace and
restart) and `apps/plywood-accounts-round101.apk`. Optional `.env`: `ENTRY_MIN_DATE=2026-11-07` (start date; `off` turns
the lock off) and `CASH_DEFAULT_PARTIES=SPH 31/10/2016,Sanjay Dhannani,Gautam Budh Baap` (the default list).

| # | Asked | Done |
|---|---|---|
| 1 | No entry before 7 November | Challan, Sale, Receipt, Payment, Transfer, Purchase, General Entry and Expense / Income: the calendar starts at **7 Nov 2026**. The server refuses an earlier date too ("Entries before 7 Nov 2026 are not allowed"), also for a manager's entry waiting for approval and for the AI Assistant. An older entry can still be edited if its date is kept. |
| 2 | Filter → All Time | General Entry, Transfer, Incomes and Expenses open on **All time**. |
| 3 | Challan STP ↔ GST | Edit STP → GST: each line takes the product's GST % (it kept 0 %), so GST %, GST value and totals are right at once. GST → STP: no GST, the STP totals as before. A Cash quotation → Tax challan the same. |
| 4 | Purchase print | **HSN** column; GST split into **CGST + SGST** (same state) or **IGST** per line and in the totals; totals only **Total Qty, Taxable Value, GST, Received, Total**; then **STP Paid, Bank Paid, Total Paid**. The purchase view also shows CGST / SGST or IGST. "Received" shows the godown the goods were received in. |
| 5 | STP by default for 3 parties | New challan for **SPH 31/10/2016, Sanjay Dhannani, Gautam Budh Baap** → **STP Challan** picked by itself (GST + STP mode). Tax Challan can still be tapped. AI Assistant the same: the party is asked first; STP unless the message says GST. |
| 6 | AI mode confirmation | **GST mode:** when the text / photo does not say GST or STP – "The current software mode is GST. Do you want to create this entry in GST mode?" – **Yes / Ha / GST** → GST; **No** → told STP needs GST + STP mode. **GST + STP:** GST / STP buttons. Challan, Sale, Quotation, Purchase, Receipt and Payment. |
| 7 | Desktop shortcuts | Read by the key's place on the keyboard (Windows, Hindi / other layouts). They work on every page, with a form or pop-up open too: Ctrl + N then Ctrl + P → the Challan closes, Purchase opens (one entry page at a time). Ctrl + 1…0, Ctrl + I / F / K, F5–F9 the same. Ctrl + S stays the form's own Save. |
| 8 | Receivables PDF hang | The PDF is now made in the background (it was built on the screen's thread – a long list froze the app), "Making the PDF…" shows at once, more than 20 pages are allowed, and a failure or a time-out shows a toast. Every list PDF uses the same code. |
| 9 | Payment page slow on phone | Balances, purchase invoices and party dues are worked out once per book instead of on every tap / key (they read every voucher each time). Customer and Supplier Payments, and their forms. |

Tests: `flutter test` 245 of 246 pass (4 new round 101 tests); the one failure (`round66 desktop Day Book layout`) was
already failing in rounds 89–100. `flutter build apk --release` and `flutter build linux --release` built with no errors
(Flutter 3.50.2; the Android Gradle Plugin was moved 9.1.0 → 9.1.1, which this Flutter needs). Windows: build on
Windows / CI from this zip.
Backend: `node scripts/round101_check.js .` passes (24 checks); rounds 91–100 checks pass.
