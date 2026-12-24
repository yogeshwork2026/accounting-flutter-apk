# Round 160 – Party Summary page, Party Summary everywhere a party is listed, paged Party Details challans (app 1.0.162+165)

Phone / desktop app + backend. Tested in the app's tests and with a backend check on a sample book (and the new
endpoints called on a local MariaDB database). Not yet tried on a real phone, a real Windows PC or the live server.

## Deploy
1. Backend: `account_backend_round160.zip` → `npm install` → restart. **No database migration** and no new .env value.
   Two new read-only report endpoints (same login and the same GST / GST + STP view as the other reports):
   - `GET /api/reports/party-summary?party=<id>&from=&to=` – overview, month-wise sales and purchases.
   - `GET /api/reports/party-summary/items?party=<id>&side=sold|purchased&level=categories|products|docs&cat=&pid=&page=&pageSize=`
2. Phone: `Accounting_1.0.162.apk` / `SmartVyapari_1.0.162.apk` (same signing key as before, installs over 1.0.161).
   Play Store: `playstore/SmartVyapari_1.0.162_build165_playstore.aab` (version code 165, live server preset).
   Windows: build from `plywood_flutter_round160.zip` (`flutter build windows --release`).
3. Checks: `node scripts/round160_check.js` (backend, no database: 19 checks) and `flutter test test/round160_test.dart`.

## 4. Party Summary – new page
Header: the party's name (code, Debtor / Creditor, mobile, area), the **Date Range** filter (presets + From / To on one
line; on a phone the period line with the filter icon) and the **Party Ledger** button beside it (an icon on a phone).
The date range filters every tab.

- **Summary**
  - Overview: Last Sales Date, Last Purchase Date, Last Receipt Date, Last Payment Date, Number of Sales Invoices,
    Total Sales, Sale Returns (when there are any), Number of Purchase Invoices, Total Purchases, Total Received,
    Total Paid.
  - Sales month-wise (oldest month first): invoices and amount per month, with the total.
  - Purchases month-wise (oldest month first), with the total.
- **Sold**: categories with the total quantity sold → tap a category → its products (total qty, last sold date and the
  rate on that sale) → tap a product → every challan / sale with the qty and rate on it. Newest first everywhere.
  "All products" shows every product without picking a category. A challan opens its Challan Details.
- **Purchased**: the same with purchases: categories → products (last purchased date and rate) → purchase invoices
  (tap one → Purchase details).
- Lists load 20 rows at a time; the next 20 come as you scroll down.

What counts: approved challans and sales without challan (Pending and Cancelled challans are not sales yet; sale
returns are listed separately in the Overview and not in Sold). Purchases: accepted invoices (pending / rejected ones are
left out). The rate in Sold is the rate typed on the challan; in Purchased it is the line amount ÷ qty (before GST).
Receipts / payments: Receipt / Payment entries of the party (opening balances are not counted).

## 5. Where Party Summary opens
- **Challan Details**: "Party Summary" button next to "Party ledger".
- **Debtors & Creditors** (Debtors / Creditors / All tabs = the Outstanding page from the Dashboard's Outstanding
  cards), **Customers** and **Suppliers** lists, **Receivables (Party-wise)** and the Dashboard's **Due Debtors** list:
  tapping a party now opens its Party Summary (was: its ledger). The ⋮ menu has both **Party Summary** and
  **Party Ledger**. The small "Ledger" button on the row is still there.
- **Party Details** (Debtor · … / Creditor · …): "Party Summary" button next to "Ledger".

## 6. Party Details – Challan list
- From and To are on one row (also on a phone); a small ✕ clears them.
- The list loads 20 challans (or purchases for a creditor) at a time; the next 20 come as you scroll (before: the
  first 100 at once). The line above the list says "20 of 57 challans shown" until all are in.

## Files
Backend: `src/services/partySummary.service.js` (new), `src/routes/reports.routes.js`, `scripts/round160_check.js` (new).
App: `lib/pages/party_summary.dart` (new), `details.dart`, `reports_more.dart`, `parties.dart`, `extra_pages.dart`,
`dashboard.dart`, `test/round160_test.dart` (new), `test/round158_test.dart` (Due Debtors now opens Party Summary),
`pubspec.yaml` 1.0.162+165.

Full test suite: all pass except the same 3 older tests that already failed before this round (round 112 ×2 "⋮ menu",
round 66 "desktop Day Book layout").
