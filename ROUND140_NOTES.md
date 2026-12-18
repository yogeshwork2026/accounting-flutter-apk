# Round 140 – challan date from the chat message · Super Admin module access per shop

App version 1.0.142 (build 144). Backend and app both changed: deploy the backend first.
Round 140 includes rounds 136 to 139.

## Deploy
1. Backend: `account_backend_round140.zip` over the current folder. **No migration and no `.env` change** (the module
   access is kept in the existing `shops.features` column). `npx prisma generate`, then `pm2 restart`.
2. App: APK `plywood_accounts_1.0.142.apk` (same signing key, installs over 1.0.141). Windows / Linux: build from
   `plywood_flutter_round140.zip` as before (`flutter build windows --release`).
3. Checks: `node scripts/round140_check.js .` (34 checks, no database). App: `flutter test test/round140_test.dart` (5 tests).

Every shop starts with **Full Module Access**, so nothing changes for a shop until the Super Admin picks Custom.

## 1. Pending Challan & SPH Orders – the challan date is the date of the chat message
- Cause of the 31/10 date in SPH Orders: the SPH party is named **SPH 31/10/2016**, and the date reader took
  "31/10/2016" from the party name as the challan date.
- Now a challan made with Dispatch (Pending Challan and SPH Orders, text or photo orders) always gets the **date the chat
  message was sent** (India time). It is never a fixed date, today's date, or a date read from the party name or the text.
- The challan card shows the date with **(date of the chat message)** and a **Change date** link. Pick another date and
  press Create (or Create + Print): the challan is made with that date, and the card shows **(changed)**. Make Any
  Changes can still change the date too.
- The AI Assistant itself is not changed (it still asks the date or takes the one you say).

## 2. Super Admin – module access per shop
- **Super Admin › Shops › ⋮ › Module access**, and the same choice on **Add shop**:
  - **Option 1 – Full Module Access**: every module and feature (also modules added later).
  - **Option 2 – Custom Module Access**: a tick for each module, grouped (Main, Books, Masters, Entries, Reports,
    WhatsApp & APIs), with All / None for each list.
- Modules in the list: AI Assistant, Pending Orders, SPH Orders, GST Mode (always on, it is the normal view), GST + STP
  Mode, Approvals, Pending Actions, Day Book, Categories & Sub-Categories, Products & Stocks, Debtors, Creditors,
  Debtors & Creditors, Challans, Sales, Purchases, Quotations, Receipt, Payment, Transfer, Expenses, Incomes, General
  Entry, Opening Balance, Receivables, Vouchers, Ledger, Challan Report, GST Summary, Reports, Capital, Bank Details,
  Activity Log, WhatsApp Activity, WhatsApp Message Settings, Share Statement, GST Data API.
  The list comes from the server, so a module added later shows there by itself and is on until it is unticked.
- **Dashboard cards**: a tick for each card (Pending Challan, SPH Orders, Challans, Day Book, Stock in godown, Due and
  Locked Debtors, Outstanding receivable / payable, Receipt, Payment, Total sale, Total purchase, Bank balance, STP, Net
  GST and the four Pending Actions cards). A card of a module that is off is never shown.
- **WhatsApp templates**: a tick for each template (Challan approved, Birthday, Anniversary, Share Statement, Weekly
  Statement, Payment Due Reminder). An unticked template is not sent for that shop and does not show in its Settings.
- A shop with Custom access shows a **Custom modules** tag on its card in the Shops list.
- Changes apply within about 30 seconds, with no new login (the apps read the shop's access again every 2 minutes, at
  once when the server refuses a module, and on pull-to-refresh).

## 3. A module that is off is hidden and refused
- In the apps (desktop, web and the APK) a module that is off has no menu item, no Create menu entry or Ctrl shortcut,
  no Dashboard card, no Users › Permissions row and no buttons. Examples: GST + STP Mode off → the GST + STP choice is
  not in the Filters menu; SPH Orders off → no SPH Orders card or chat; Share Statement off → no Share Statement
  buttons; WhatsApp Message Settings off → no WhatsApp section in Settings; GST Data API off → no GSTIN lookup. This
  also applies to the shop's Admin.
- Opening a hidden page another way (search, shortcut, an old link) shows "This module is not enabled for your shop".
- **The server refuses it too** (403, "This module is not enabled for your shop. Please contact the Super Admin."), for
  any app or a direct API call:
  - the module's API (e.g. `/api/ai`, `/api/approvals`, `/api/quotations`, `/api/purchases`, the receipt / payment /
    expense / income / transfer / opening vouchers, new challans or sales, the Day Book / Receivables / Challan Report /
    GST / Sales Register / Capital / Bank Details reports, the order chats, Share Statement, WhatsApp Activity and
    WhatsApp settings), and changes of Categories, Products, Debtors, Creditors and Bank accounts;
  - GST + STP Mode off: nobody in the shop gets the GST + STP view, not even the Admin;
  - the AI Assistant cannot read or change a module that is off (also for the Admin);
  - WhatsApp: a template that is off is not sent (challan approved, wishes, statements, reminders);
  - GST Data API off: no GSTIN lookup;
  - Dashboard: the figures of cards that are off are not sent;
  - Approvals off: a Manager's change is saved at once (nobody could approve it); new challans and purchases still wait
    in their own Pending approval tab as before.
- Lists that every form needs (products, parties, categories, banks to pick from) still load, so a challan can be made
  when Products & Stocks is off; only that module's own page and its changes are closed.

## Checks
- Backend: `round140_check` 34 checks pass; `round139_check` to `round135_check` still pass.
- App: `flutter analyze` no errors. New `test/round140_test.dart` (5 tests): the card shows the chat message date, Change
  date sends the new date, pages / rights / GST + STP / order chats / cards / templates follow the shop's modules (also for
  the Admin), Full access is unchanged, the Super Admin's Full / Custom form. The whole test suite gives the same result
  as round 139 (one older Day Book layout test, `round66_test`, already failed before this round).
- Not tested here: a real MSG91 send and a real MySQL database (the checks run without a database).
