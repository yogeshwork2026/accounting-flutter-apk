# Round 151 – mouse selection, General Entry search, Ctrl + R confirm, leftover Tally keys (version 1.0.153, build 155)

Desktop app. Not yet tried on a real Windows PC.

## 1. Mouse on entry lists
- **One click** picks the entry (purple bar; ↑ / ↓ / Enter go on from it). **Double click** opens its details page.
- All tables that open entries (Challans, Purchases, Receipts, Payments, Day Book, Ledgers, Party ledger, reports …)
  and the Pending / SPH Orders list. Buttons inside a row (Edit, Delete, Print …) still work on one click.
- The phone app is unchanged (one tap opens).

## 2. General Entry – party search
- Each result shows the **full party name** (wraps onto 2–3 lines instead of being cut to nothing) and, under it, the
  **type**: Party · GST · Debtor / Party · STP · Debtor / Creditor, Expense, Income, Bank (GST in purple, STP in orange).
  Hovering shows the name and type in a tooltip.

## 3. Ctrl + R
- Entry picked on a list: Ctrl + R asks "Hide this entry from the list?" – **Enter hides**, Esc cancels. The cursor
  comes back to the list. Ctrl + U still brings it back.
- No entry picked (the cursor not on a list): Ctrl + R opens **New Receipt**.

## 4. Leftover Tally keys
- **Alt + A** (Add voucher): on a ledger a new entry of the picked entry's kind (as Alt + I); on another list page it
  presses the page's "+ New …" button.
- **Alt + X** (Cancel voucher): on a list, the picked entry opens and its Delete is asked; on a details page, Delete is
  asked (deleted entries can be restored from the Deleted tab).
- **Ctrl + F9** (Debit note): the app has no purchase return yet – a message says so (waiting on the choice of building it).
- F1 / Settings › Keyboard Shortcuts updated.

## Review of today's earlier requests (rounds 146–150)
All points are in: keyboard lists, Tally keys, focus on main buttons, period filter calendar, Ctrl + R / U, Backspace,
Ctrl + ` / Ctrl + 1 … 0, Dashboard quick keys, loaders, challan edit after payment. Open item: Purchase return / Debit note.

## Checks
- flutter analyze: no errors. New tests test/round151_test.dart (2); round146, round66 and round150 tests updated for
  double click and the Ctrl + R question. Full suite: all pass except the old round66 "desktop Day Book layout".
- APKs: Accounting_1.0.153.apk, SmartVyapari_1.0.153.apk – versionCode 155, same signing certificate.
