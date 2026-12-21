# Round 148 – desktop keyboard (Tally first), WhatsApp share and fixes (version 1.0.150+152)

1. **Share → WhatsApp** (Windows / Linux app): the PDF is saved in Downloads, WhatsApp Web opens with a short note;
   if the browser cannot be opened the WhatsApp desktop app (whatsapp://) is used. On Windows the file is also put on
   the clipboard, so Ctrl + V in the chat attaches it; the Downloads folder opens with the file picked. (`common.dart`
   whatsappShareFile; the old gmailShareFile name now goes to WhatsApp.)
2. **F5 on an open receipt → payment, F6 on an open payment → receipt** (also a "Make payment (F5)" / "Make receipt
   (F6)" button on the details page). The new form opens with the same party, amount, date and account; only after it
   is saved is the old entry deleted (Deleted tab), so no duplicate and the ledger shows just the new one.
   (`payments.dart` convertMoneyVoucher; forms got a `saved` callback that Cancel never calls.)
3. **Alt + G**: the highlighted page stays in view while ↑ / ↓ move (wraps round, Page Up / Down), with a coloured
   border and the Enter mark.
4. **Transfer page**: the No column (only "–", transfers have no number) is gone; the Action column keeps full-size
   icons (a long "From → To" column squeezed them to a few pixels) – this fixes every list with an Action column.
5. **Alt + M**: Alt + M again gives the keyboard back to the page; ↑ / ↓ scroll the menu with the picked item.
6. **F2 / Alt + F2** (Tally "change period"): the From date of the page's filter takes the keyboard. Type the date,
   Enter → To, Enter → Reset, Enter resets. On pages with the Filters button the filter box opens with the keyboard
   on From; Enter on To applies. F4 / Space open the calendar.
7. **Keyboard**: Ctrl + Tab / Ctrl + Shift + Tab (also Ctrl + PgDn / PgUp) go through a page's tabs
   (Pending → Approved → All → Deleted → Pending). In lists ← / → (or Shift + ← / →) scroll sideways when the entry has
   no buttons or past its last button. Details pages of expenses / incomes / transfers / general entries and of
   receipts / payments now have Share too (every list action is on the details page).
8. **Bank account numbers** in every account dropdown and search ("HDFC Bank · A/c 5010…"): Transfer, General Entry,
   Receipt, Payment, Expense / Income, Challan, Purchase, Ledger, Reports. Ledgers and prints keep the plain name.
9. **Bill type**: GST mode – GST is the bill type everywhere; GST + STP mode – a new Challan / Sale / Purchase starts
   with the cursor on the Bill type.
10. **Same product on several lines** (Challan, Sale, Purchase on the desktop app): the product page always adds a new
   line, also for a product already on the form (its own Qty and rate).
11. **Pending / SPH Orders**: opening an order puts the keyboard on its main action (Dispatch / Create) with a ring;
   closing it comes back to the list on that order.
12. **Incomplete Products / Dealers**: after a save only that entry leaves the list (if it is complete now); the list
   is not reloaded from the top, so it keeps its place. Reopening the page loads it fresh.

**Tally keys added**: F2 / Alt + F2 period, F4 Contra (Transfer), F5 / F6 convert, Ctrl + A accept (save),
Ctrl + Q quit the open form, Alt + C create from a box, Alt + P print, Alt + D delete, Alt + W WhatsApp share,
Alt + E edit (on a details page). **Settings › Keyboard Shortcuts** (desktop) opens the full list (also F1), Tally keys
first, then the keys that work differently, then the app's own.

Not done in this round: Tally Ctrl + F8 / Ctrl + F9 (credit / debit note), Alt + 2 / Alt + A / Alt + X, F10 – F12.

Tests: `test/round148_test.dart` (6), `round141_test.dart` updated for the Bill type start (+1). Full suite: 453 pass;
only the old round66 "desktop Day Book layout" fails, as before. flutter analyze: no errors.
Not tried: a real Windows PC (WhatsApp Web / app, clipboard) or a phone.
