# Round 156 – Party-Wise Product Rates, GST / STP / Both Party tabs in the Search row (computer), Ledger balances by period, Ctrl + R hides at once (version 1.0.158, build 160)

Phone and desktop app + backend. Built on round 155 with the new SmartVyapari logo. Not yet tried on a real phone, a real Windows PC or the live server.

## Deploy
1. Backend: `account_backend_round156.zip` → `npm install` → `npx prisma migrate deploy` → restart.
   One new, additive migration: `20270113100000_round156_party_rates` (new table `party_rates`). No new .env value.
   **Deploy the backend before handing out the new app** – an older server has no `/api/party-rates` (the app then
   just uses the selling price, as before).
2. Phone: **`Accounting_1.0.158.apk`** and **`SmartVyapari_1.0.158.apk`** (built here; package in.accountingproject.accounting,
   versionCode 160, the saved signing key SHA-256 163de355…d674, so each installs over the earlier APK as an update).
   Windows: build from `plywood_flutter_round156.zip` (`flutter build apk --release` / `flutter build windows --release`);
   version 1.0.158+160. The zip has both brands and is set to Accounting (like the round 155 both-brands zip); for SmartVyapari run
   `dart run tool/set_brand.dart smartvyapari` first.
3. Checks: `node scripts/round156_check.js .` (backend, no database: 25 checks) and `flutter test test/round156_test.dart` (9 tests)
   + `flutter test test/round150_test.dart`.

## 1. Product Inventory › Party-Wise Product Rates (Admin)
- New page in the left menu under **Product Inventory**, after Products & Stocks. Only the Admin sees it (a Manager
  does not; the server refuses a Manager's save too).
- Fields: **Party** (type to search), **Product Category** (filters the Product list; a sub-category's products count
  under its category), **Product** (type to search, shows the code and the default rate), **Rate (₹)**.
- Picking a party and a product fills **Rate** with the product's **default rate** (its selling price). Under the box:
  "Default rate: ₹100". If that party already has its own rate for the product, the box shows that rate and the line
  says "Saved for this party: ₹92" – Save then updates it (one rate per party + product).
- **Save rate** saves it for that party and that product only. Other parties are not changed.
- The list under the form: **Saved party rates** with Party, Product, Category, Default rate, Party rate, Updated by,
  and **Edit** (loads the row back into the form – the button says Update rate) and **Delete** (the party goes back to the
  default rate). Search box for party / product / category. Phone: one card per row.
- Every save / change / delete is written to the Activity Log.

## 2. Challans use the party rate
- **Manual challan** (New Challan, phone and computer): picking a product fills the party's own rate when it has one,
  else the default rate (selling price), as before.
  - Change the party after adding products: the rates the form filled by itself follow the new party. A rate typed by
    hand is never changed.
  - Under the Rate box a "Party rate ₹92" hint appears (tap to use it), next to "Last to this party".
  - The rate is shown as it is (like the selling price) on Inclusive, Exclusive and STP challans.
- **AI Assistant challan** (chat, voice, photo / PDF, the chat's challan form and the challan review card, Pending
  Orders → Dispatch): every place that offered or filled the "saved rate" now uses the party's rate first, else the
  selling price. "The saved rate of Gurjan Ply 18mm is ₹92 – keep it or edit it?" says the party's rate.
  A rate written in the message / photo is still used as written.
- **Not changed**: Quotations and Sales (without challan) keep the selling price, and Purchases are not affected.

## 3. Debtors & Creditors – computer layout
- On the computer, the **GST Party · STP Party · Both Party** tabs are now in the **same row as the Search box**
  (Search · tabs · Filter · ⋮), the same height as the Search box. There is no separate row for them any more.
- GST mode shows only GST Party there, as before. The phone layout is not changed (the tabs share their own row under
  Search, so they are never cut on a narrow screen).

## 4. Party Ledger – balances by period, and back to default
- **All**: the GST balance, STP balance and Total balance cards show the complete outstanding balance (every entry).
- **Till Today / Till Yesterday / Custom (with a To date)**: the three cards show the GST, STP and Total balance **as on
  the end date** of the period (only the entries dated up to it), with "as on 20 Dec 2026" under each amount. They now
  agree with the "Closing on …" line. Worked out on the server (`rangeBalances` in /api/reports/ledger), so the GST /
  STP split is exact. A Custom range with only a From date ends today, so it shows the complete balance.
- In GST mode only the GST and Total cards are shown, as before (STP is not shown in GST mode at all).
- Opening another page (left menu, Dashboard, …) while a ledger is open puts the ledger back to its default state:
  All, Total balance (every account), no custom dates. A ledger opened again always starts that way too.

## 5. Desktop app – Ctrl + R hides at once
- **Ctrl + R** (and Alt + R) on a list entry hides it **at once** – no "Hide entry" question any more. Totals and running
  balances are worked out without it, as before; nothing is deleted. Ctrl + U still brings back the last one hidden.
- The hide lasts only while you stay on that page / ledger: leave it (another page, close the ledger) and come back,
  and every entry is shown again. A different party's ledger never starts with entries hidden.
- The keyboard help (F1) says so.

## Checks
- Backend: `node scripts/round156_check.js .` – 25 checks pass (party rate found by party + product only; AI chat, form,
  photo and create_challan use it; quotation does not; ledger balances as on the period's end date). Round 155 and 154 checks still pass.
- App: flutter analyze – no errors. `test/round156_test.dart` – 9 tests pass (menu, the page on phone and computer,
  New Challan fills / refills the party rate and keeps a typed rate, Quotation unchanged, the Debtors & Creditors tabs are
  in the Search row on the computer and in their own row on the phone, ledger balances by period and reset).
  `test/round150_test.dart`: Ctrl + R hides with no question; leaving the page shows the entry again.
