# Round 150 – Tally shortcuts, keyboard navigation and challan edit (version 1.0.152, build 154)

Desktop app (Windows / Linux / Mac) unless a point says otherwise. Not yet tried on a real Windows PC or phone.

## 11. Edit a challan after approval and full payment (all challan types)
- The block "₹… is already received against the GST bill, so the GST bill cannot be less than that" is removed.
  An approved, fully paid challan can now be saved with any rate / amount.
- How the money is worked out (same rule the books already use – receipts clear the party's dues oldest first):
  - **Amount goes down** (e.g. ₹8,860 → ₹8,810 with ₹8,860 received): the challan stays fully paid and the extra
    ₹50 stays with the party as **advance (credit)**.
  - **Amount goes up** (₹8,860 → ₹8,890): the extra ₹30 is **outstanding** from the party.
  - No receipt / payment entry is added or changed by the edit (no duplicates). The challan's sale entries
    (GST, STP part, ledger) are replaced, never added twice. The Challan Activity history keeps the edit (before / after).
- The edit form shows a blue note while editing: "₹8,860 received · new total ₹8,810 · ₹50 goes to the party's advance
  (credit) on save" (or "… ₹30 will be outstanding"). The save message repeats it.
- The challan's details page shows **Party advance (credit)** under Balance due when the party has an advance.
- Backend: no server change was needed (the server already re-works "paid" from the receipts). New check script:
  `node scripts/round150_check.js .` – lower / higher edit, advance, outstanding, no receipt change (all pass).

## 1. Ctrl + R / Ctrl + U – hide and bring back entries (like Tally)
- On any entry list (Ledger, Party ledger, Challans, Day Book …): **Ctrl + R** hides the entry the cursor is on;
  **Ctrl + U** brings back the last hidden one (press again for the one before). Alt + R / Alt + U work the same (Tally ERP 9).
- While entries are hidden a yellow note says how many, and the list's **Debit / Credit totals and the running Balance
  are worked out again without them**. Ctrl + U puts them back and the figures return.
- Nothing is deleted or changed in the books – it is a view only. Every entry shows again when the app restarts.
- Ctrl + R outside a list is still New Receipt.

## 2. Backspace goes back
- On every details page (challan, sale, receipt, payment, purchase, entry, party …), the party ledger pop-up and the
  print view: Backspace (when not typing in a box) closes it and returns to the list. In a box it deletes text as usual.
  Entry forms are never closed by Backspace.

## 3. More Tally shortcuts (all in F1 and Settings › Keyboard Shortcuts)
- Ctrl + R / Ctrl + U (Alt + R / Alt + U) hide / unhide · Alt + F12 date filter (Tally Range) · Page Up / Page Down on a
  details page = the entry above / below in the list it was opened from (Tally: previous / next voucher) · Backspace back.

## 4 & 5. Arrow keys on lists and ledgers
- ↑ / ↓ from a button above the list, the period choice or the Search box now go onto the entries (not to Search).
- On the last entry ↓ scrolls the page and the cursor stays on that entry; on the first entry ↑ scrolls up and stays.
- Far down a long ledger the picked entry is always drawn and kept on screen (it used to "disappear").

## 6. Filter shortcut
- **F2 / Alt + F2 / Alt + F12** on a list: the date filter opens with the From calendar. On the Party ledger it picks
  **Custom** and opens the From calendar; on the Account ledger the From calendar. Pick with the arrow keys, Enter →
  the To calendar opens, Enter applies and the cursor goes onto the entries.

## 7. Ledger rows open their details
- A Purchase row in a ledger now opens the purchase **details page** (not the print screen). Receipt / Payment rows
  not loaded in the app are read from the server and open their details. Global search and the Purchase invoice lists
  also open details.

## 8. Page shortcuts from any page
- **Ctrl + `** Dashboard. **Ctrl + 1 … 9, 0** = the Dashboard cards in their order: 1 Challans, 2 Day Book, 3 Stock in
  godown, 4 Due Debtors, 5 Locked Debtors, 6 Outstanding receivable, 7 Outstanding payable, 8 Receipt, 9 Payment,
  0 Total sale. A card your shop does not show is skipped (the next moves up). (The old Ctrl + 2 = Challans,
  Ctrl + 3 = Purchases … list is replaced on the desktop app.)

## 9. Dashboard quick keys (not while typing in a box)
- C Challans · P / Pending → Pending Challan · O Outstanding payable (O R → receivable) · S STP · G Net GST ·
  God / Sto Stock in godown · D Day Book · Du Due Debtors · L Locked · R Receivable · Receip Receipt · Pa Payable ·
  Paym Payment · Pu Purchase · T Total sale · B Bank · Sp SPH Orders. Letters typed within a second add up.
  The card gets the purple ring; Enter opens it. Full list in F1.

## 10. Loaders
- Opening a details page, an edit form or a print view now shows a small "Opening challan…" note at the top while its
  data comes; a second click meanwhile is ignored; a failure shows its message. The app is not blocked.
- Save / update / delete keep the existing "Saving, please wait…" loader (blocks double clicks) and the top progress bar.

## Checks
- flutter analyze: no errors (the 3 old warnings only).
- New tests: test/round150_test.dart (7). Full suite: 458 pass; only the old round66 "desktop Day Book layout" fails
  (same as before this round).
- APKs: Accounting_1.0.152.apk and SmartVyapari_1.0.152.apk, versionCode 154, same signing certificate.
