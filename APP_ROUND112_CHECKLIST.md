# Round 112 – app checklist (version 1.0.112+112)

**Files**
- `plywood_flutter_round112.zip` (app)
- `account_backend_round112.zip` (backend)
- `apps/plywood-accounts-round112.apk` (phone)

**Backend update:** no migration and no new .env keys. Restart only. If round 111 is not on the server yet, run its migration first (see `ROUND111_NOTES.md`).

1. **Debtors & Creditors: date period.** This page also opens from the Outstanding receivable / payable cards.
   - A new row above the cards has **Till today** (the default), **Till yesterday** and **Custom**, plus the **From date** and **To date** boxes.
   - Till today shows every entry from the beginning up to today. Till yesterday stops at yesterday.
   - Custom or a typed date shows any period. With a From date, only that period's entries count, without the opening balance.
   - The cards, the category rows, the party list and the PDF all follow the period. The period is printed on the PDF.
2. **Print, Download and Share**
   - **Desktop (Windows / Linux):** **Print** opens the printer dialog directly and **Download** saves the PDF to Downloads. There is no Share button. The list's CSV export is now labelled "Excel (CSV)" (it was wrongly called "Export PDF").
   - **Phone (APK):** **Print**, **Download** (saved to the phone's Downloads) and **Share**. Share opens the phone's own share sheet (WhatsApp, Gmail, Drive…).
   - The same buttons are on each category row (icons only) and on top for all categories.

**Tests**
- `test/round112_test.dart` has 4 tests: the period, nav from the Outstanding cards, the desktop buttons and the phone buttons.
- Full suite: 324 pass, 3 skipped, and 1 fails: `round66 desktop Day Book layout`, which has been failing since round 89.

**Not tried on a real device here:** printing to a real printer, and the share sheet on a real phone.
