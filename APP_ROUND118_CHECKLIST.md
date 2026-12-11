# Round 118: load only what each page needs (step B, the list pages)

Deploy: there is **no migration**. Replace the backend code, restart it, then install the new APK (1.0.118+119).
Check: `node scripts/round116_check.js . ../plywood_flutter` (40 checks, all pass). The older check scripts give the same results as before.
The backend and the APK go together. An older server does not send the new row fields. With an older server the app still works, but the cells listed in the table below show the book's figures only once the book has come in.

## What changed
After sign-in, only the masters come (round 117). Until now, almost every page still waited behind "Loading entries…" until the rest of the book had downloaded. These pages now **open at once**: their list comes from their own server API, and the server sends each row with the figures the phone used to work out from the whole book.

| Page | Before (worked out on the phone from the whole book) | Now |
|---|---|---|
| Challans, Sales | Received on the STP part, red name (due 30+ days), "return of" number | The server sends `stpPaid`, `dueDays`, `dueSince` and `retNo` with each row |
| Customer Payments (receipts) | "Cleared" column (which challans each receipt paid) | The server sends `al` with each receipt (the same allocation rules) |
| Supplier Payments | The supplier's bill number of the invoice | The server sends `invBillNo` |
| Customers / Suppliers | The four cards (Debtors, receivable, advance, over credit limit) and the red name | The server sends `summary.kpi` and `dueDays` per row |
| Purchases, Expenses, Incomes, Transfer, General Entry, Products & Stock, Quotations, Vouchers, Ledger, Receivables, Reports, Categories, Approvals, Pending Actions | Already used their own APIs; only the page gate waited for the book | Open at once. The Purchases "Payment" cell shows "…" until the book is in. |

Opening Balance, Bank Details, Settings and the AI Assistant still wait for the book, inside the page.

**Every action that works on the whole book waits for it**, behind the usual loader: Print / Share / Approve / Edit / Delete / Cancel / Return / Payments / Deposit / Accept / Reject / New entry forms, and the card lists. Saves always wait for it, so nothing is lost.

When the book arrives, the pages only redraw. The lists are **not** loaded again, and a phone list scrolled down is not sent back to page 1.

## API (backend)
- `GET /api/challans?page=…`: each row also has `stpPaid`, `dueDays`, `dueSince` and `retNo` (for a return).
- `GET /api/vouchers?page=…`: a Receipt row also has `al` (what it cleared); a Payment against an invoice has `invBillNo`.
- `GET /api/reports/parties?page=…`: rows also have `dueDays` / `dueSince`, and `summary.kpi` = `{parties, outer, due, dueN, adv, advN, over, settled}`.
- New `src/lib/rowInfo.js` works these out once per book (memoized) from the shop's shared book.

## Tests
- App: the full suite passes (342), apart from the old `round66 desktop Day Book layout` test, which has been failing since round 89. `test/round117_test.dart` now has 7 tests.
- Backend: 40 checks.
