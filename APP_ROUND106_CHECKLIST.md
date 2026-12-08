# App round 106 – GST number & Company name for parties (URP), phone General Entry search, Enter = new line in chats, pointer cursor, party search on the Dashboard

Files: `plywood_flutter_round106.zip` (app), `account_backend_round106.zip` (backend – **one migration**: run
`npx prisma migrate deploy`, then restart), `apps/plywood-accounts-round106.apk` (phone). Windows: build on Windows / CI
from the app zip as before (version 1.0.106; the setup installs over the old version).

## Backend .env (new, optional) – GST details lookup
The GST portal has no open API, so the Company name is fetched through a GST verification provider. Set one of:
* `GST_API_KEY=<key>` → uses https://sheet.gstincheck.co.in/check/<key>/<GSTIN> (the default provider), or
* `GST_API_URL=https://…/{gstin}?key={key}` (+ optional `GST_API_HEADERS={"x-api-key":"…"}`) for any other provider
  that answers JSON (the GST portal's lgnm / tradeNam, or legal_name / trade_name, legalName / tradeName are read).
Without it everything works; the form says "The GST details lookup is not set up on the server … type the company
name yourself".

| # | Asked | Done |
|---|---|---|
| 1 | Phone: New General Entry – Party, Expense, Income, Bank in one search | Phone app: under "Credit (Cr.) – To" and under "Debit (Dr.) – By" the same search as the desktop: type a name → parties (GST and STP each), expense heads, income heads and bank / cash accounts, each with its category. A tap (or the keyboard's Search key = the first result) adds the line filled in, with the amount still short on that side; the keyboard closes so the new line shows. The (+) is still there. |
| 2.1 | Enter = new line in AI Assistant, Pending Challan, SPH Orders | Desktop app: Enter (and Shift + Enter) now makes a new line in the message box; the message is sent **only by the Send button**. The box grows up to 5 lines (4 in a challan's thread). Phone: unchanged (Enter was already a new line). |
| 2.2 | Pointer cursor | Flutter shows the arrow over buttons on Windows / Linux (the hand only on the web). Now every button, icon button, menu, list row, checkbox, switch, chip, the (+) menus, the bottom bar, search results, a chat message that opens its thread, the bilty photo, the microphone in the inputs, dropdowns and date boxes show the **hand**; a disabled button shows the arrow. A test hovers every clickable thing on General Entry, Party, Receipt and Challan forms and checks the hand. |
| 3.1 | GST Number at the top, optional | Add / Edit Debtor and Creditor: a new **GST registration** box at the top – **GST number** first (the cursor starts there), optional. Saved with or without it. **A party without a GST number is never in Incomplete Dealers** (Dashboard count and Pending Actions list; the card now says "GST parties missing phone, email, birthday or anniversary"). |
| 3.2 | Company Name under it, from the GSTIN | **Company name** right under the GST number, optional. When 15 valid characters are typed the server looks the GSTIN up and fills the Company name with the registered trade name (legal name when there is none); the line under the GST number shows "Registered: <legal name> · Trade name · Active · <state>". The name can be changed by hand; a name the user typed is never replaced by a lookup. A wrong / unregistered GSTIN shows a message and nothing is changed. |
| 3.3 | URP tag | No GST number → **URP · Unregistered** tag on the form, the party is saved with `urp = true` (new database column `urp`; parties saved before without a GSTIN are marked URP by the migration). Removing the GSTIN later makes it URP again; adding one clears it. **Party view:** a "GST registered" or "URP · Unregistered" tag next to Debtor / Creditor, and in Details: GST number (or "Not entered"), GST status ("URP – Unregistered Person" / "Registered · state code 27"), Company, PAN (from the GSTIN). The ledger PDF shows "GST No.: URP (Unregistered)". |
| + | Dashboard search: parties too, click opens the ledger (phone and desktop) | The Dashboard search now finds **parties** first – by name, company, code (DEB-007), mobile / alternative mobile or GST number – with "Debtor / Creditor · mobile · GSTIN or URP". A click (or Enter on the first result) opens that party's **ledger**. Only the parties of pages the user may open (Customers / Suppliers) are shown. Challans, receipts, payments, purchases and bank work as before. |

## Tests
* `flutter test` – 286 pass, 3 skipped; the one failure (`round66 desktop Day Book layout`) was already failing in
  rounds 89–105. New `test/round106_test.dart` (8 tests: phone General Entry search, URP rule, Debtor form order / save
  without GSTIN, GSTIN fills the Company name and a typed name is kept, pointer cursor audit of four desktop forms,
  Material buttons hand / disabled arrow, Dashboard party search). Two older tests were changed to the new behaviour
  (round 102 "phone: no search", round 98 "no Company name").
* Backend: `node scripts/round106_check.js .` – 18 pass (Incomplete dealers skip URP parties, URP saved / sent / changed
  on edit, GSTIN check digit, provider answers, "not set up" message). Rounds 91–105 checks pass (round 98's "a missing
  GST number still counts" changed to the new rule). `prisma validate` OK.
* Not tried against a live GST provider (needs your key) or a live MySQL database here.
