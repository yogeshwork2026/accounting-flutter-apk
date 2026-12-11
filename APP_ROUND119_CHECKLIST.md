# Round 119: no whole book on the phone (step C: Challans, Receipts, Payments)

Deploy: there is **no migration**. Replace the backend code, restart it, then install the APK (1.0.119+120). The backend and the APK go together.
Check: `node scripts/round116_check.js . ../plywood_flutter` (45 checks, all pass). The older check scripts give the same results as before.

## What changed
- **The whole book (`/api/data`) is no longer downloaded after sign-in or a GST ⇄ STP switch, not even in the background.** Only the masters come (settings, categories, parties, products, users), together with two small totals:
  - **stock**: the stock of every product (and per godown) and the purchase totals for the average cost, over the whole shop;
  - **nos**: the highest number used for each number prefix (GST-26-27-, RCP-, PAY-, QT- …), so a new number goes on from it.
- An action loads **only the rows of its party**, with `GET /api/data?part=slice&parties=ID`: the party's challans and returns, every entry with the party on either side (its opening balance too), its quotations and, for a supplier, its purchase lines. With these rows, every figure of that party is the same as on the whole book: balance, dues, advance, credit limit, the 45-day stop, what each receipt cleared, and the payments of each challan. Each party is loaded once and kept.
- Stock on the phone = what the loaded rows add up to + the server's total of all the other rows. Editing a challan therefore moves the stock exactly as before.
- **A save sends only what changed** (the same row-by-row difference as before), now on the loaded rows. For example, a new receipt sends the receipt and the paid amount of the challans it cleared.
- After a delete or restore, the loaded parties and the totals are fetched again (small). When another device saves something, the masters and the loaded parties are fetched again.

### Done in this round (no whole book)
- **Challans / Sales**: New, Edit, Approve (with the payment), Cancel, Delete, Sale return, Payments, Print / Share, WhatsApp PDF after approval, Challan details. The party picked on the form is loaded when it is picked. The Save button checks the dues and credit limit on that party's rows.
- **Quotations**: New, Edit, Print, Make challan.
- **Receipts**: New (also from the Create menu), Edit (also moving a receipt to another customer), Delete, Deposit cheque, Voucher / Share, details. The PDF of the list uses what the server sends with each receipt.
- **Supplier payments**: New, Edit, Delete, Voucher / Share, details.
- **Party details** (Debtor / Creditor), receipt / payment / purchase details.

### Still on the whole book, downloaded only when one of these is opened
Purchases (forms, accept / reject), Expenses / Income / Transfer / General Entry forms, Customer / Supplier edit, Product edit and stock adjust, Opening Balance, Bank Details, Settings, AI Assistant. **Next round:** Purchases and Expenses / Transfer / General Entry. After that: Parties, Products and Opening balances.

## Tests
- App: the full suite passes (349), apart from the old `round66 desktop Day Book layout` test, which has been failing since round 89. There are 4 new tests in `test/round119_test.dart`:
  - sign-in never downloads the whole book;
  - stock, average cost and new numbers count the rows that are not on the phone;
  - a party's rows load once, and its balance and the stock add up;
  - a receipt sends only the receipt and the challan it paid.
- Backend: 45 checks.
