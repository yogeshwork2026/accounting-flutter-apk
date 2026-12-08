# App round 105 – Receipt / Payment amount, mouse wheel qty, AI form (Qty / Rate, PCS / SQFT)

Files: `plywood_flutter_round105.zip` (app), `account_backend_round105.zip` (backend – no migration, replace and
restart), `apps/plywood-accounts-round105.apk` (phone). Windows: build on Windows / CI from the app zip as before
(version 1.0.105; the setup installs over the old version).

| # | Asked | Done |
|---|---|---|
| 1 | Receipt: amount from the party's bill | Desktop and phone: picking the **customer** (or changing the **Account** Tax / STP) fills **Amount** with what that party still owes on it (hint "Outstanding of this account · change it if needed"). A typed amount is never overwritten; after Save the next receipt starts with the new due. |
| 1 | Payment: amount from the bill | Picking the **supplier** picks the oldest unpaid bill and its due is in **Amount at once** (before, the box showed only after a payment method was picked). Picking another bill / opening balance fills its due. Picking the method keeps an amount you typed (an auto amount is limited to what that cash / bank account has, as before). |
| 2 | Mouse wheel on Qty | Challan (and Sale / Quotation, the same form) and Purchase: with the cursor in a **Qty** box the wheel **up adds 1, down takes 1 off** (never below 0; 2.5 → 3.5). The page does not scroll then; with the cursor elsewhere the wheel scrolls the page. |
| AI 1 | PDF with 54 products → 58 | Backend round 105: two readings of the page that wrote 4 rows differently added those rows again; now a row is added only while the list is short of the rows counted. Text PDFs: only numbered item rows (no address / bank / repeated header rows). See ROUND105_NOTES.md. |
| AI 2 | Qty / Rate not shown right on the form | The boxes were 78 / 96 px with "Qty " / "Rate ₹ " written inside, so "10" showed as "Qty 1(". Now the column heads say Qty / Rate and the boxes show only the number, wider (104 / 124 px; amount 96 px). Narrow phone form keeps the label inside (it has no heads). |
| AI 3 | SQFT products: PCS or SQFT | The chat asks PCS or SQFT when the unit is not clear. The form shows the unit picked: **PCS** "12 Pcs = 144 sq.ft · rate per sq.ft", **SQFT** "144 sq.ft = 12 Pcs · rate per sq.ft". A small **PCS / SQFT** switch on the line changes it (qty converted, rate per sq.ft kept, amount unchanged). Confirm sends the unit; saved like the manual form. |
| AI 4 | 0.99968 PCS | Shown and saved as **1** when that close to a whole number (within 0.01 + 0.1 % of the count); real fractions kept. Server and form use the same rule. |

## Tests
* `flutter test` – 279 pass, 3 skipped; the one failure (`round66 desktop Day Book layout`) was already failing in
  rounds 89–104. New `test/round105_test.dart` (6 tests: wheel step, wheel on a focused Qty box only, receipt amount
  from the outstanding, near-whole pieces, AI form Qty / Rate shown in full, PCS / SQFT switch keeps the amount).
* Backend: `node scripts/round105_check.js .` – 16 pass; rounds 91–104 checks pass (older checks: same results as
  round 104).
* `flutter build linux --release` and `flutter build apk --release` built with no errors (Flutter 3.50.2).
