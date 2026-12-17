# Round 135 – Product & Stock Management (Admin)

App version 1.0.137 (build 139). Backend and app both changed: deploy the backend first.

## 1. Product view – full Recent Sales / Recent Purchases, 10 per page
- Products & Stocks › a product: **Recent sales** and **Recent purchases** now show the product's complete history
  (every approved sale line and every purchase line), newest first, 10 rows a page with **Previous / Next** and
  "1–10 of 57 · page 1 / 6". The section header shows the total count.
- Server: `GET /api/data?part=product&id=…` also returns `sales` and `buys` (all lines). The old latest-8 lists are
  still sent for older app versions.
- Purchase rate was shown as ₹0.00 (a purchase line keeps the amount, not the rate). It is now amount ÷ qty.

## 2. Purchase "could not be found" – fixed
- Cause: when the phone does not hold the whole book, the purchase invoice was looked up only on the phone.
- Now the invoice (and its supplier's rows) is loaded from the server first, and the row opens the **Purchase details**
  page (Print, Party ledger, Edit). The same applies to the purchase list on a Creditor's page.

## 3. Edit on Sale / Challan and Purchase details
- Challan / Sale details: **Edit** (next to Print, Party ledger, Activity) opens the challan / sale form with the
  record loaded. Same rules as the list: the Admin edits any challan that is not cancelled; a user with the Edit tick
  of Challan (or Sales) edits too, and the change to an approved one waits for the Admin's approval. A challan with a
  sale return asks to delete the return first (unchanged rule).
- Purchase details: **Edit** opens the purchase form with the invoice loaded (Admin, or a user with the Purchase Edit
  tick). Not shown on a rejected purchase.
- After saving, the details page shows the new values.

## 4. Product delete – wrong "has transactions"
- Cause: the server also counted challans in the **Deleted** tab (kept 7 days, not in the books) as transactions, so a
  product with no visible sale / purchase could not be deleted.
- Now only live documents block a delete: challans / sales (any status, not deleted), purchase invoices and quotations.
  The message names them, e.g. "Product has transactions and cannot be deleted: purchase PUR-2026-27-0094".
- A product that is only on a challan in the Deleted tab is deleted; the confirm box names that challan, and the
  product's line is taken off it (the rest of that challan can still be restored). Opening stock goes with the product.
- New read endpoint: `GET /api/products/:id/usage` → `{ used, message, challans, purchases, quotes, deleted }`.

## Checks
- Backend: `node scripts/round135_check.js .` – 14 checks, all pass.
- App: `flutter test test/round135_test.dart` – 4 tests pass. Full suite: only the old round66 "desktop Day Book
  layout" test fails, the same as on round 133/134.
